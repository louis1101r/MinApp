import AuthenticationServices
import CryptoKit
import Foundation
import Security
import SwiftUI
import UIKit

/// Login hos Google og afsendelse af træninger til Google Health.
/// Træninger ligger i en kø i UserDefaults, til de er sendt, så de overlever manglende net og udløbet login.
@MainActor
@Observable
final class GoogleHealth {
    private static let clientID = "935284162719-60ihj7h4vsr7m5b9pf6mi75ho6nit278.apps.googleusercontent.com"
    private static let scheme = "com.googleusercontent.apps.935284162719-60ihj7h4vsr7m5b9pf6mi75ho6nit278"
    private static let redirect = scheme + ":/oauth2redirect"
    private static let scopes = [
        "https://www.googleapis.com/auth/googlehealth.activity_and_fitness.writeonly",
        "https://www.googleapis.com/auth/googlehealth.sleep.readonly",
        "https://www.googleapis.com/auth/googlehealth.health_metrics_and_measurements.readonly",
        "https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly"
    ].joined(separator: " ")
    private static let scopesKey = "gh_scopes"
    private static let healthKey = "gh_health"
    private static let endpoint = "https://health.googleapis.com/v4/users/me/dataTypes/exercise/dataPoints"
    private static let enabledKey = "gh_enabled"
    private static let queueKey = "gh_queue"
    private static let keychainAccount = "google_refresh_token"

    /// Forbindelsen er slået til. Forbliver sand, når login udløber, så træninger stadig kommer i kø.
    private(set) var enabled: Bool
    private(set) var needsLogin = false
    private(set) var queue: [GoogleWorkout] = []
    private(set) var busy = false
    private(set) var lastError: String?
    /// Antal træninger sendt, siden appen startede.
    private(set) var sentCount = 0
    /// De tilladelser, Google gav ved sidste login.
    private(set) var grantedScopes: String
    /// Søvn, hvilepuls og HRV fra Google Health.
    private(set) var health: HealthDaily?
    private(set) var fetchingHealth = false
    private(set) var healthError: String?

    /// Skridt og aktive minutter kræver læseadgang til aktivitet (kom til senere: log ind igen).
    var hasActivityAccess: Bool {
        grantedScopes.contains("activity_and_fitness.readonly")
    }

    var hasReadAccess: Bool {
        grantedScopes.contains("sleep.readonly") && grantedScopes.contains("health_metrics_and_measurements.readonly")
    }
    /// Over 4 timer: venter på, at brugeren siger ja på slutskærmen.
    var longPending: GoogleWorkout?

    @ObservationIgnored private var accessToken: String?
    @ObservationIgnored private var accessExpiry = Date.distantPast
    @ObservationIgnored private var session: ASWebAuthenticationSession?
    @ObservationIgnored private var anchor: AuthAnchor?

    init() {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        grantedScopes = UserDefaults.standard.string(forKey: Self.scopesKey) ?? ""
        if let d = UserDefaults.standard.data(forKey: Self.healthKey) {
            health = try? JSONDecoder().decode(HealthDaily.self, from: d)
        }
        if let d = UserDefaults.standard.data(forKey: Self.queueKey),
           let q = try? JSONDecoder().decode([GoogleWorkout].self, from: d) {
            queue = q
        }
    }

    // MARK: - kø

    /// Kaldes af finish().
    func workoutFinished(_ w: GoogleWorkout) {
        guard enabled else { return }
        if w.isLong {
            longPending = w
        } else {
            enqueue(w)
        }
    }

    func sendLongPending() {
        guard let w = longPending else { return }
        longPending = nil
        enqueue(w)
    }

    private func enqueue(_ w: GoogleWorkout) {
        if !queue.contains(where: { $0.id == w.id }) { queue.append(w) }
        saveQueue()
        flush()
    }

    private func saveQueue() {
        UserDefaults.standard.set(try? JSONEncoder().encode(queue), forKey: Self.queueKey)
    }

    /// Sender det, der ligger i køen.
    func flush() {
        guard enabled, !needsLogin, !busy, !queue.isEmpty else { return }
        busy = true
        Task {
            await sendAll()
            busy = false
            // En træning kan være kommet i køen, mens der blev sendt.
            if lastError == nil && !needsLogin && !queue.isEmpty { flush() }
        }
    }

    private func sendAll() async {
        for w in queue {
            do {
                try await send(w)
                queue.removeAll { $0.id == w.id }
                saveQueue()
                sentCount += 1
                lastError = nil
            } catch GHError.loginExpired {
                needsLogin = true
                lastError = nil
                return
            } catch {
                lastError = (error as? GHError)?.text ?? error.localizedDescription
                return
            }
        }
    }

    private func send(_ w: GoogleWorkout, retry: Bool = true) async throws {
        let token = try await validToken()
        guard let url = URL(string: Self.endpoint) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: w.body())
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) { return }
        // Allerede sendt.
        if code == 409 { return }
        if code == 401 && retry {
            accessToken = nil
            try await send(w, retry: false)
            return
        }
        throw GHError.http(code, Self.errorMessage(data))
    }

    private static func errorMessage(_ data: Data) -> String {
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let e = o["error"] as? [String: Any],
           let m = e["message"] as? String {
            return m
        }
        return String(decoding: data.prefix(200), as: UTF8.self)
    }

    // MARK: - login

    func connect() async {
        lastError = nil
        do {
            let verifier = Self.randomString()
            let state = Self.randomString()
            let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
            var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
            c?.queryItems = [
                URLQueryItem(name: "client_id", value: Self.clientID),
                URLQueryItem(name: "redirect_uri", value: Self.redirect),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: Self.scopes),
                // Ellers giver Google ikke et nyt refresh-token med de nye tilladelser.
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state)
            ]
            guard let url = c?.url else { return }
            let callback = try await webAuth(url)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func item(_ n: String) -> String? { items.first { $0.name == n }?.value }
            if let e = item("error") { throw GHError.text("Google afviste login: " + e) }
            guard item("state") == state, let code = item("code") else {
                throw GHError.text("Login gav ikke et gyldigt svar.")
            }
            let o = try await tokenRequest([
                "client_id": Self.clientID,
                "code": code,
                "code_verifier": verifier,
                "grant_type": "authorization_code",
                "redirect_uri": Self.redirect
            ])
            let granted = (o["scope"] as? String) ?? ""
            if !granted.contains("activity_and_fitness.writeonly") {
                throw GHError.text("Du skal give MinApp lov til at tilføje træninger. Prøv igen, og sæt flueben ved tilladelsen.")
            }
            if let r = o["refresh_token"] as? String {
                Keychain.set(r, account: Self.keychainAccount)
            }
            storeAccess(o)
            grantedScopes = granted
            UserDefaults.standard.set(granted, forKey: Self.scopesKey)
            enabled = true
            needsLogin = false
            UserDefaults.standard.set(true, forKey: Self.enabledKey)
            flush()
            if hasReadAccess { await refreshHealth() }
        } catch GHError.cancelled {
            return
        } catch {
            lastError = (error as? GHError)?.text ?? error.localizedDescription
        }
    }

    func disconnect() {
        Keychain.delete(account: Self.keychainAccount)
        accessToken = nil
        accessExpiry = .distantPast
        enabled = false
        needsLogin = false
        lastError = nil
        longPending = nil
        queue = []
        saveQueue()
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        grantedScopes = ""
        UserDefaults.standard.removeObject(forKey: Self.scopesKey)
        health = nil
        healthError = nil
        UserDefaults.standard.removeObject(forKey: Self.healthKey)
    }

    // MARK: - læsning: søvn, hvilepuls og HRV

    /// Henter igen, hvis det er mere end 30 minutter siden.
    func refreshHealthIfDue() {
        guard enabled, !needsLogin, hasReadAccess, !fetchingHealth else { return }
        if let h = health, Date().timeIntervalSince1970 * 1000 - h.fetchedAt < 10 * 60 * 1000 { return }
        Task { await refreshHealth() }
    }

    func refreshHealth() async {
        guard enabled, !needsLogin, hasReadAccess, !fetchingHealth else { return }
        fetchingHealth = true
        defer { fetchingHealth = false }
        do {
            let cal = Calendar.current
            let f = ISO8601DateFormatter()
            f.timeZone = TimeZone(secondsFromGMT: 0)
            let since = f.string(from: Date().addingTimeInterval(-Double(Readiness.window + 1) * 86_400))
            var h = HealthDaily()
            var token: String?
            for _ in 0..<5 {
                var q = ["filter": "sleep.interval.end_time >= \"" + since + "\"", "pageSize": "25"]
                if let token { q["pageToken"] = token }
                let r = Readiness.parseSleep(try await get("sleep/dataPoints:reconcile", q), calendar: cal)
                h.sleep.merge(r.nights) { a, b in max(a, b) }
                token = r.next
                if token == nil { break }
            }
            h.rhr = try await daily("daily-resting-heart-rate", object: "dailyRestingHeartRate", field: "beatsPerMinute")
            h.hrv = try await daily("daily-heart-rate-variability", object: "dailyHeartRateVariability",
                                    field: "averageHeartRateVariabilityMilliseconds")
            // Fejler pulsen, beholdes søvn, hvilepuls og HRV, og den gamle puls bruges.
            var pulseProblem: String?
            do {
                h.hrHist = try await heartRate(existing: health?.hrHist ?? [:])
            } catch GHError.loginExpired {
                throw GHError.loginExpired
            } catch {
                h.hrHist = health?.hrHist
                pulseProblem = "Kunne ikke hente puls: " + ((error as? GHError)?.text ?? error.localizedDescription)
            }
            // Vægt, fedtprocent, skridt og aktive minutter: fejler de, beholdes de gamle værdier.
            h.weight = (try? await rollup("weight", object: "weight", prefer: ["avg", "mean", "last"], days: 90))
                .map { $0.mapValues { $0 > 1000 ? $0 / 1000 : $0 } } ?? health?.weight
            h.bodyFat = (try? await rollup("body-fat", object: "bodyFat", prefer: ["avg", "mean", "last"], days: 90)) ?? health?.bodyFat
            if hasActivityAccess {
                h.steps = (try? await rollup("steps", object: "steps", prefer: ["sum"], days: 60)) ?? health?.steps
                h.azm = (try? await rollup("active-zone-minutes", object: "activeZoneMinutes", prefer: ["sum"], days: 60)) ?? health?.azm
            }
            h.fetchedAt = Date().timeIntervalSince1970 * 1000
            health = h
            healthError = pulseProblem
            UserDefaults.standard.set(try? JSONEncoder().encode(h), forKey: Self.healthKey)
        } catch GHError.loginExpired {
            needsLogin = true
        } catch {
            healthError = "Kunne ikke hente søvn og puls: " + ((error as? GHError)?.text ?? error.localizedDescription)
        }
    }

    /// Puls per minut de sidste 28 dage som histogram per dag. Hele dage, der allerede er hentet,
    /// hentes ikke igen; i går og i dag hentes altid. Google tillader højst 14 dage per kald.
    private func heartRate(existing: [String: [Int]]) async throws -> [String: [Int]] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: today) else { return existing }
        var start = yesterday
        for back in stride(from: 28, through: 2, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            if existing[Readiness.dayKey(d, calendar: cal)] == nil {
                start = d
                break
            }
        }
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(secondsFromGMT: 0)
        var fetched: [String: [Int]] = [:]
        let end = Date()
        var chunkStart = start
        while chunkStart < end {
            let chunkEnd = min(cal.date(byAdding: .day, value: 13, to: chunkStart) ?? end, end)
            var token: String?
            for _ in 0..<5 {
                var body: [String: Any] = [
                    "range": ["startTime": f.string(from: chunkStart), "endTime": f.string(from: chunkEnd)],
                    "windowSize": "60s",
                    "pageSize": 10000
                ]
                if let token { body["pageToken"] = token }
                let page = Strain.parseRollup(try await post("heart-rate/dataPoints:rollUp", body),
                                              calendar: cal, into: &fetched)
                if page.points > 0 && page.used == 0 {
                    throw GHError.text("ukendt pulsformat (felter: " + page.keys.joined(separator: ", ") + ")")
                }
                token = page.next
                if token == nil { break }
            }
            chunkStart = chunkEnd
        }
        // Hentede dage erstatter de gemte. Dage uden puls gemmes tomme, så de ikke hentes igen.
        let startKey = Readiness.dayKey(start, calendar: cal)
        var out = existing.filter { $0.key < startKey }
        var d = start
        while d <= today {
            let k = Readiness.dayKey(d, calendar: cal)
            out[k] = fetched[k] ?? Strain.emptyHist()
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        let cutoff = Readiness.dayKey(cal.date(byAdding: .day, value: -35, to: today) ?? today, calendar: cal)
        return out.filter { $0.key >= cutoff }
    }

    private func post(_ path: String, _ body: [String: Any], retry: Bool = true) async throws -> Data {
        let token = try await validToken()
        guard let url = URL(string: "https://health.googleapis.com/v4/users/me/dataTypes/" + path) else {
            throw GHError.text("Ugyldig adresse.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) { return data }
        if code == 401 && retry {
            accessToken = nil
            return try await post(path, body, retry: false)
        }
        throw GHError.http(code, Self.errorMessage(data))
    }

    /// En daglig datatype, kun de sidste 90 dage gemmes.
    /// Én værdi per dag via dataPoints:dailyRollUp (højst 90 dage per kald).
    private func rollup(_ type: String, object: String, prefer: [String], days: Int) async throws -> [String: Double] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let from = cal.date(byAdding: .day, value: -days, to: today),
              let to = cal.date(byAdding: .day, value: 1, to: today) else { return [:] }
        func civil(_ d: Date) -> [String: Any] {
            let c = cal.dateComponents([.year, .month, .day], from: d)
            return ["date": ["year": c.year ?? 0, "month": c.month ?? 0, "day": c.day ?? 0]]
        }
        var out: [String: Double] = [:]
        var token: String?
        for _ in 0..<3 {
            var body: [String: Any] = ["range": ["start": civil(from), "end": civil(to)], "windowSizeDays": 1, "pageSize": 90]
            if let token { body["pageToken"] = token }
            let r = Readiness.parseDailyRollup(try await post(type + "/dataPoints:dailyRollUp", body), object: object, prefer: prefer)
            out.merge(r.values) { _, b in b }
            token = r.next
            if token == nil { break }
        }
        return out
    }

    private func daily(_ type: String, object: String, field: String) async throws -> [String: Double] {
        var out: [String: Double] = [:]
        var token: String?
        for _ in 0..<5 {
            var q: [String: String] = [:]
            if let token { q["pageToken"] = token }
            let r = Readiness.parseDaily(try await get(type + "/dataPoints", q), object: object, field: field)
            out.merge(r.values) { _, b in b }
            token = r.next
            if token == nil { break }
        }
        let cutoff = Readiness.dayKey(Date().addingTimeInterval(-90 * 86_400), calendar: .current)
        return out.filter { $0.key >= cutoff }
    }

    private func get(_ path: String, _ query: [String: String], retry: Bool = true) async throws -> Data {
        let token = try await validToken()
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let qs = query.map { k, v in
            k + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.joined(separator: "&")
        let address = "https://health.googleapis.com/v4/users/me/dataTypes/" + path + (qs.isEmpty ? "" : "?" + qs)
        guard let url = URL(string: address) else { throw GHError.text("Ugyldig adresse.") }
        var req = URLRequest(url: url)
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) { return data }
        if code == 401 && retry {
            accessToken = nil
            return try await get(path, query, retry: false)
        }
        throw GHError.http(code, Self.errorMessage(data))
    }

    private func webAuth(_ url: URL) async throws -> URL {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.keyWindow
        let provider = AuthAnchor(window: window ?? ASPresentationAnchor())
        anchor = provider
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: Self.scheme) { callback, error in
                if let callback {
                    cont.resume(returning: callback)
                } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                    cont.resume(throwing: GHError.cancelled)
                } else {
                    cont.resume(throwing: error ?? GHError.cancelled)
                }
            }
            s.presentationContextProvider = provider
            session = s
            s.start()
        }
    }

    private func validToken() async throws -> String {
        if let t = accessToken, accessExpiry > Date().addingTimeInterval(60) { return t }
        guard let refresh = Keychain.get(account: Self.keychainAccount) else { throw GHError.loginExpired }
        let o = try await tokenRequest([
            "client_id": Self.clientID,
            "grant_type": "refresh_token",
            "refresh_token": refresh
        ])
        storeAccess(o)
        guard let t = accessToken else { throw GHError.text("Google gav ikke adgang.") }
        return t
    }

    private func storeAccess(_ o: [String: Any]) {
        accessToken = o["access_token"] as? String
        let sec = (o["expires_in"] as? NSNumber)?.doubleValue ?? 3000
        accessExpiry = Date().addingTimeInterval(sec)
    }

    private func tokenRequest(_ params: [String: String]) async throws -> [String: Any] {
        guard let url = URL(string: "https://oauth2.googleapis.com/token") else { return [:] }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let form = params.map { k, v in
            k + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.joined(separator: "&")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(form.utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let o = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if (200..<300).contains(code) { return o }
        // Refresh-token udløbet eller tilbagekaldt.
        if (o["error"] as? String) == "invalid_grant" { throw GHError.loginExpired }
        let msg = (o["error_description"] as? String) ?? (o["error"] as? String) ?? "ukendt fejl"
        throw GHError.http(code, msg)
    }

    private static func randomString() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ d: Data) -> String {
        d.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private enum GHError: Error {
    case cancelled
    case loginExpired
    case text(String)
    case http(Int, String)

    var text: String {
        switch self {
        case .cancelled: return "Login blev afbrudt."
        case .loginExpired: return "Login er udløbet."
        case .text(let s): return s
        case .http(let c, let m): return "Google svarede \(c): \(m)"
        }
    }
}

private final class AuthAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let window: ASPresentationAnchor

    init(window: ASPresentationAnchor) {
        self.window = window
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window
    }
}

enum Keychain {
    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.louis.MinApp.google",
            kSecAttrAccount as String: account
        ]
    }

    static func set(_ value: String, account: String) {
        delete(account: account)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// Afsnittet på Program-fanen.
struct GoogleHealthSection: View {
    @Environment(TrainingStore.self) private var store

    var body: some View {
        let g = store.google
        Sec {
            SectionTitle(text: "Google Health")
            if !g.enabled {
                Text("Send dine egne træninger til Google Health som styrketræning, når du afslutter, og hent din søvn, hvilepuls og HRV til parathed på forsiden. Data bliver på telefonen. Makkerens træninger sendes ikke.")
                    .smallMuted()
                Button("Forbind med Google") {
                    Task { await g.connect() }
                }
                .buttonStyle(BlockButtonStyle(outline: true, small: true))
            } else {
                Text(statusText(g))
                    .smallMuted()
                if g.needsLogin {
                    Button("Log ind igen") {
                        Task { await g.connect() }
                    }
                    .buttonStyle(BlockButtonStyle(outline: true, small: true))
                } else if !g.queue.isEmpty {
                    Button(g.busy ? "Sender…" : "Send nu") { g.flush() }
                        .buttonStyle(BlockButtonStyle(outline: true, small: true))
                        .disabled(g.busy)
                }
                if !g.needsLogin {
                    if !g.hasReadAccess {
                        Text("Giv også adgang til søvn, hvilepuls og HRV, så forsiden kan vise parathed og søvn. Google spørger om tilladelserne, når du logger ind.")
                            .smallMuted()
                        Button("Giv adgang til søvn og puls") {
                            Task { await g.connect() }
                        }
                        .buttonStyle(BlockButtonStyle(outline: true, small: true))
                    } else {
                        Text(healthText(g))
                            .smallMuted()
                        Button(g.fetchingHealth ? "Henter…" : "Hent søvn og puls nu") {
                            Task { await g.refreshHealth() }
                        }
                        .buttonStyle(BlockButtonStyle(outline: true, small: true))
                        .disabled(g.fetchingHealth)
                        if !g.hasActivityAccess {
                            Text("Giv også adgang til skridt og aktive minutter fra dit Fitbit Air. Log ind igen, og sæt flueben ved aktivitet.")
                                .smallMuted()
                            Button("Giv adgang til skridt") {
                                Task { await g.connect() }
                            }
                            .buttonStyle(BlockButtonStyle(outline: true, small: true))
                        }
                    }
                }
                Button("Afbryd forbindelsen") { g.disconnect() }
                    .buttonStyle(TextLinkStyle(color: T.red))
            }
            if let e = g.healthError {
                Text(e)
                    .font(.system(size: 13))
                    .foregroundStyle(T.red)
                    .textSelection(.enabled)
            }
            if let e = g.lastError {
                Text(e)
                    .font(.system(size: 13))
                    .foregroundStyle(T.red)
                    .textSelection(.enabled)
            }
        }
    }

    private func healthText(_ g: GoogleHealth) -> String {
        guard let h = g.health else { return "Søvn og puls er ikke hentet endnu." }
        let t = Date(timeIntervalSince1970: h.fetchedAt / 1000)
        let f = DateFormatter()
        f.locale = Locale(identifier: "da_DK")
        f.dateFormat = "d. MMM 'kl.' HH:mm"
        var s = "Hentet \(f.string(from: t)): \(h.sleep.count) nætter, \(h.rhr.count) dage med hvilepuls, \(h.hrv.count) dage med HRV."
        // Puls (til strain): minutter med puls i dag og i går, så det kan ses, om Google har nye data.
        let cal = Calendar.current
        let today = Readiness.dayKey(Date(), calendar: cal)
        let yday = Readiness.dayKey(cal.date(byAdding: .day, value: -1, to: Date()) ?? Date(), calendar: cal)
        if let hist = h.hrHist {
            let m0 = Strain.minutes(hist[today] ?? [])
            let m1 = Strain.minutes(hist[yday] ?? [])
            s += " Puls: \(m0 / 60) t \(m0 % 60) min i dag, \(m1 / 60) t \(m1 % 60) min i går."
        } else {
            s += " Ingen puls hentet."
        }
        if let st = h.steps?[today] { s += " Skridt i dag: \(Int(st))." }
        return s
    }

    private func statusText(_ g: GoogleHealth) -> String {
        if g.needsLogin {
            return "Login er udløbet. Dine træninger venter (\(g.queue.count)) og sendes, når du logger ind igen."
        }
        if !g.queue.isEmpty {
            return "Forbundet. \(g.queue.count) træning(er) venter på at blive sendt."
        }
        if g.sentCount > 0 {
            return "Forbundet. \(g.sentCount) træning(er) sendt, siden appen blev åbnet."
        }
        return "Forbundet. Dine træninger sendes, når du afslutter."
    }
}
