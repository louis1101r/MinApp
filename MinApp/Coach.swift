import Foundation
import Observation

/// En besked i coach-chatten.
struct CoachMessage: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var role: String
    var text: String
    var ts: Double
}

/// Noget coachen må huske om dig. Gemmes kun, når du har godkendt det.
struct CoachFact: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var text: String
}

/// AI-coachen: chat med Claude ud fra dine data. API-nøglen ligger kun i telefonens Keychain.
@Observable
@MainActor
final class Coach {
    private(set) var messages: [CoachMessage] = []
    private(set) var facts: [CoachFact] = []
    /// Coachens forslag til ting, den skal huske. Venter på godkendelse.
    private(set) var proposals: [String] = []
    private(set) var busy = false
    var error: String?
    private(set) var hasKey = false

    private static let keyAccount = "anthropic-api-key"
    private static let messagesKey = "coach_messages"
    private static let factsKey = "coach_facts"
    private static let proposalsKey = "coach_proposals"

    init() {
        let d = UserDefaults.standard
        messages = Self.decode(d.data(forKey: Self.messagesKey)) ?? []
        facts = Self.decode(d.data(forKey: Self.factsKey)) ?? []
        proposals = Self.decode(d.data(forKey: Self.proposalsKey)) ?? []
        hasKey = Keychain.get(account: Self.keyAccount) != nil
    }

    private static func decode<V: Decodable>(_ data: Data?) -> V? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(V.self, from: data)
    }

    private func persist() {
        let d = UserDefaults.standard
        let e = JSONEncoder()
        d.set(try? e.encode(Array(messages.suffix(80))), forKey: Self.messagesKey)
        d.set(try? e.encode(facts), forKey: Self.factsKey)
        d.set(try? e.encode(proposals), forKey: Self.proposalsKey)
    }

    // MARK: - nøgle

    func setKey(_ raw: String) {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        Keychain.set(k, account: Self.keyAccount)
        hasKey = true
        error = nil
    }

    func removeKey() {
        Keychain.delete(account: Self.keyAccount)
        hasKey = false
    }

    // MARK: - hukommelse

    func approve(_ s: String) {
        proposals.removeAll { $0 == s }
        if !facts.contains(where: { $0.text == s }) { facts.append(CoachFact(text: s)) }
        persist()
    }

    func reject(_ s: String) {
        proposals.removeAll { $0 == s }
        persist()
    }

    func deleteFact(_ f: CoachFact) {
        facts.removeAll { $0.id == f.id }
        persist()
    }

    func clearChat() {
        messages = []
        error = nil
        persist()
    }

    // MARK: - chat

    private func system(_ context: String) -> String {
        var s = """
        Du er Louis' personlige coach i træningsappen MinApp: styrke og hypertrofi. Han har 5+ års erfaring og træner 3–6 gange om ugen. \
        Svar på dansk, kort og direkte, typisk 2–6 sætninger, og vær konkret ud fra dataene nedenfor (vægte, sæt, søvn, HRV, strain). \
        Sig det ærligt, hvis dataene ikke rækker til et svar. Du er ikke læge: ved smerter, skader eller sygdom råder du ham til at tale med en læge eller fysioterapeut. \
        Når han fortæller noget varigt om sig selv, der er nyttigt for fremtidige råd (skader, udstyr, mål, skema, præferencer), \
        så skriv til sidst én linje per ting, der starter med "HUSK: " efterfulgt af en kort sætning. Appen spørger ham, før det gemmes. \
        Gentag ikke ting, der allerede står under "Det ved du om Louis".
        """
        if !facts.isEmpty {
            s += "\n\n# Det ved du om Louis\n" + facts.map { "- " + $0.text }.joined(separator: "\n")
        }
        s += "\n\n# Data fra appen\n" + context
        return s
    }

    /// Sender en besked. Returnerer false ved fejl (teksten bliver så i feltet).
    func send(_ raw: String, context: String) async -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return false }
        busy = true
        error = nil
        defer { busy = false }
        let msg = CoachMessage(role: "user", text: text, ts: Date().timeIntervalSince1970 * 1000)
        messages.append(msg)
        let turns = CoachCore.window(messages.map { CoachCore.Turn(role: $0.role, text: $0.text) }, max: 24)
        switch await call(system: system(context), turns: turns, effort: "medium", maxTokens: 16000, timeout: 120) {
        case .text(let reply):
            let split = CoachCore.splitFacts(reply)
            messages.append(CoachMessage(role: "assistant", text: split.text.isEmpty ? "Noteret." : split.text,
                                         ts: Date().timeIntervalSince1970 * 1000))
            for f in split.facts where !proposals.contains(f) && !facts.contains(where: { $0.text == f }) {
                proposals.append(f)
            }
            persist()
            return true
        case .refusal:
            messages.removeAll { $0.id == msg.id }
            error = "Claude ville ikke svare på det. Prøv at formulere det anderledes."
            return false
        case .failure(let e):
            messages.removeAll { $0.id == msg.id }
            error = e
            return false
        }
    }

    /// Dagens korte besked fra coachen (morgenbeskeden og knappen i chatten). Gemmes ikke i chatten.
    func briefing(context: String, timeout: TimeInterval) async -> String? {
        let ask = "Skriv dagens morgenbesked til mig: højst 3 korte sætninger. Hvordan sov jeg, hvor klar er jeg, hvad skal jeg træne i dag, og hvor hårdt (strain-mål). Ingen overskrift, ingen HUSK-linjer."
        let r = await call(system: system(context), turns: [CoachCore.Turn(role: "user", text: ask)],
                           effort: "low", maxTokens: 4000, timeout: timeout)
        if case .text(let t) = r { return CoachCore.splitFacts(t).text }
        return nil
    }

    /// Læg en besked fra coachen ind i chatten (knappen "Dagens besked").
    func briefingToChat(context: String) async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        if let t = await briefing(context: context, timeout: 90) {
            messages.append(CoachMessage(role: "assistant", text: t, ts: Date().timeIntervalSince1970 * 1000))
            persist()
        } else if error == nil {
            error = "Kunne ikke hente dagens besked. Prøv igen."
        }
    }

    private func call(system: String, turns: [CoachCore.Turn], effort: String, maxTokens: Int,
                      timeout: TimeInterval) async -> CoachCore.Reply {
        guard let key = Keychain.get(account: Self.keyAccount) else {
            return .failure("Indsæt din API-nøgle under Program først.")
        }
        var req = URLRequest(url: CoachCore.url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue(CoachCore.apiVersion, forHTTPHeaderField: "anthropic-version")
        req.setValue(CoachCore.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        do {
            req.httpBody = try JSONSerialization.data(
                withJSONObject: CoachCore.body(system: system, turns: turns, effort: effort, maxTokens: maxTokens))
            let (data, resp) = try await URLSession.shared.data(for: req)
            return CoachCore.parse(data, status: (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            return .failure("Ingen forbindelse til Claude: " + error.localizedDescription)
        }
    }
}

// MARK: - dine data som tekst til coachen

extension TrainingStore {
    func coachContext(now: Date = Date()) -> String {
        var out: [String] = []
        let df = DateFormatter()
        df.locale = Locale(identifier: "da_DK")
        df.dateFormat = "EEEE d. MMMM yyyy 'kl.' HH:mm"
        out.append("Nu: " + df.string(from: now))

        if let r = healthReadiness() {
            var s = "Parathed: " + (r.percent.map { "\(Int($0.rounded())) %" } ?? "lærer stadig dit niveau")
            if !r.reasons.isEmpty { s += " (" + r.reasons.joined(separator: ", ") + ")" }
            out.append(s)
            if let m = r.sleepMinutes {
                var t = "Søvn i nat: \(m / 60) t \(m % 60) min"
                if let p = r.sleepPercent { t += ", \(Int(p.rounded())) % af normalt" }
                out.append(t)
            }
        } else if let hint = healthHint() {
            out.append("Søvn og puls: ingen data (" + hint + ")")
        }
        if let h = google.health {
            if let k = h.hrv.keys.max(), let v = h.hrv[k] { out.append("Seneste HRV (RMSSD): \(Int(v.rounded())) ms (\(k))") }
            if let k = h.rhr.keys.max(), let v = h.rhr[k] { out.append("Seneste hvilepuls: \(Int(v.rounded())) (\(k))") }
        }
        if let f = fitScore() { out.append("Fit Score i dag: \(jsInt(f.score)) (parathed 50 %, søvn 30 %, balance i ugens strain 20 %)") }
        if let s = todaySteps() { out.append("Skridt i dag indtil nu: \(jsInt(s))") }
        if let st = google.health?.steps, !st.isEmpty {
            let last7 = st.keys.sorted().suffix(8).dropLast()
            if !last7.isEmpty { out.append("Skridt per dag de forrige dage: " + last7.map { "\($0) \(jsInt(st[$0] ?? 0))" }.joined(separator: ", ")) }
        }
        if let b = latestBody() {
            out.append("Kropsvægt: \(fmt((b.weight * 10).rounded() / 10)) kg (\(b.date))" + (b.bodyFat.map { ", fedtprocent \(fmt(($0 * 10).rounded() / 10)) %" } ?? ""))
        }
        if let t = todayLoad(), let p = t.percent {
            var s = "Strain i dag indtil nu: \(Int(p.rounded())) % (50 % = en normal dag)"
            if let r = t.range { s += ", dagens mål \(Int(r.low.rounded()))–\(Int(r.high.rounded())) %" }
            out.append(s)
        }
        let w = loadWeek(.louis)
        if !w.setsPerGroup.isEmpty {
            out.append("Sæt per muskelgruppe de sidste 7 dage: "
                + w.setsPerGroup.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
        let rec = recommend()
        if !rec.groups.isEmpty { out.append("Appens anbefaling i dag: " + rec.groups.joined(separator: " + ")) }
        let last = lastTrained(.louis)
        out.append("Sidst trænet: " + Catalog.tg.map { "\($0) \(agoTxt(last[$0]))" }.joined(separator: ", "))

        let logs = recentLogs(.louis, 8)
        if !logs.isEmpty {
            out.append("\nSeneste træninger (ældste først; sæt som kg×gentagelser, +tal = gentagelser i tanken):")
            for l in logs {
                var head = "- \(l.date) \(l.name)"
                if let d = l.dur { head += ", " + Logic.durText(d) }
                out.append(head)
                for e in l.entries where !e.sets.isEmpty {
                    let sets = e.sets.map { "\(fmt($0.w))×\(fmt($0.r))+\(fmt($0.rir))" }.joined(separator: ", ")
                    out.append("  \(EX(e.ex)?.n ?? e.ex): \(sets)")
                }
            }
        }
        let prs = Records.table(ix(.louis).stats).prefix(12)
        if !prs.isEmpty {
            out.append("\nRekorder (estimeret 1RM):")
            for b in prs {
                out.append("- \(EX(b.ex)?.n ?? b.ex): \(fmt(b.e1)) kg (\(fmt(b.set.w))×\(fmt(b.set.r)), \(b.date))")
            }
        }
        return out.joined(separator: "\n")
    }
}
