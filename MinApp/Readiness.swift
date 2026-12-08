import Foundation

// Parathed og søvn ud fra Google Health (Fitbit Air). Kun Foundation, så den kan testes lokalt.
//
// HRV: ln(RMSSD) som 7-dages glidende gennemsnit mod dit niveau de sidste 60 dage (anbefalet praksis
// for HRV-styret træning). Hvilepuls og søvn sammenlignes på samme måde. Afvigelserne vægtes
// (HRV 50 %, hvilepuls 30 %, søvn 20 %) og omregnes til 0–100 %, hvor 50 % er en normal dag.
// Vægtene og omregningen er appens egen tommelfingerregel, ikke en videnskabelig standard.

/// Dagsværdier fra Google Health. Nøgle: "yyyy-MM-dd" (søvn: den dag, du vågnede).
struct HealthDaily: Codable, Hashable, Sendable {
    var hrv: [String: Double] = [:]
    var rhr: [String: Double] = [:]
    var sleep: [String: Int] = [:]
    var fetchedAt: Double = 0
    /// Puls per dag som histogram: minutter per slag/min fra Strain.minBpm. Valgfri, så ældre gemte data kan læses.
    var hrHist: [String: [Int]]? = nil
    /// Skridt og minutter i aktive pulszoner per dag (kræver activity_and_fitness.readonly).
    var steps: [String: Double]? = nil
    var azm: [String: Double]? = nil
    /// Kropsvægt i kg og fedtprocent per dag (fra fx en Aria-vægt eller indtastet i Fitbit).
    var weight: [String: Double]? = nil
    var bodyFat: [String: Double]? = nil
}

enum Readiness {
    static let window = 60
    /// Så mange dage med data skal der til, før et niveau regnes som pålideligt.
    static let minDays = 14

    struct Result: Hashable, Sendable {
        /// 0–100 %. nil, mens appen stadig lærer dit niveau.
        var percent: Double?
        var learning: Bool
        /// Korte begrundelser, fx "HRV under normal".
        var reasons: [String]
        var sleepMinutes: Int?
        /// Nattens søvn mod dit gennemsnit, i procent.
        var sleepPercent: Double?
    }

    static func dayKey(_ d: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func compute(_ h: HealthDaily, now: Date, calendar: Calendar = .current) -> Result {
        let today = calendar.startOfDay(for: now)
        func key(_ back: Int) -> String {
            dayKey(calendar.date(byAdding: .day, value: -back, to: today) ?? today, calendar: calendar)
        }
        func values(_ m: [String: Double], _ r: Range<Int>) -> [Double] {
            r.compactMap { m[key($0)] }
        }
        func stats(_ v: [Double]) -> (mean: Double, sd: Double)? {
            guard v.count >= minDays else { return nil }
            let mean = v.reduce(0, +) / Double(v.count)
            let sd = (v.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(v.count)).squareRoot()
            return sd > 0 ? (mean, sd) : nil
        }

        var parts: [(z: Double, w: Double)] = []
        var reasons: [String] = []

        // HRV: ln(RMSSD), 7-dages gennemsnit mod 60-dages niveau.
        let lnHRV = h.hrv.filter { $0.value > 0 }.mapValues { log($0) }
        let recent = values(lnHRV, 0..<7)
        if let s = stats(values(lnHRV, 0..<window)), recent.count >= 3 {
            let z = (recent.reduce(0, +) / Double(recent.count) - s.mean) / s.sd
            parts.append((z, 0.5))
            if z < -0.5 { reasons.append("HRV under normal") }
            if z > 0.5 { reasons.append("HRV over normal") }
        }

        // Hvilepuls: i dag (eller i går) mod 60-dages niveau. Højere er dårligere.
        if let s = stats(values(h.rhr, 0..<window)), let v = h.rhr[key(0)] ?? h.rhr[key(1)] {
            let z = (s.mean - v) / s.sd
            parts.append((z, 0.3))
            if z < -0.5 { reasons.append("Hvilepuls over normal") }
        }

        // Søvn: i nat mod gennemsnittet af de forrige nætter.
        let sleepD = h.sleep.mapValues(Double.init)
        let night = h.sleep[key(0)]
        var sleepPercent: Double?
        let prior = values(sleepD, 1..<window)
        if let n = night, !prior.isEmpty {
            let avg = prior.reduce(0, +) / Double(prior.count)
            if avg > 0 { sleepPercent = Double(n) / avg * 100 }
        }
        if let n = night, let s = stats(prior) {
            let z = (Double(n) - s.mean) / s.sd
            parts.append((z, 0.2))
            if z < -0.5 { reasons.append("Kortere søvn end normalt") }
        }

        let hasBaseline = parts.contains { $0.w >= 0.3 }
        guard hasBaseline else {
            return Result(percent: nil, learning: true, reasons: [], sleepMinutes: night, sleepPercent: sleepPercent)
        }
        let wsum = parts.reduce(0) { $0 + $1.w }
        let z = min(max(parts.reduce(0) { $0 + $1.z * $1.w } / wsum, -2), 2)
        return Result(percent: 50 + 25 * z, learning: false, reasons: reasons,
                      sleepMinutes: night, sleepPercent: sleepPercent)
    }

    // MARK: - læsning af Google Health-svar

    /// Hovedsøvnen per vågne-dag i minutter sovet. Uden markering af hovedsøvn tages den længste.
    static func parseSleep(_ data: Data, calendar: Calendar) -> (nights: [String: Int], next: String?) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([:], nil) }
        var best: [String: (min: Int, main: Bool)] = [:]
        for p in (o["dataPoints"] as? [Any]) ?? [] {
            guard let dp = p as? [String: Any], let s = dp["sleep"] as? [String: Any],
                  let iv = s["interval"] as? [String: Any], let endStr = iv["endTime"] as? String,
                  let end = parseTime(endStr),
                  let mins = int((s["summary"] as? [String: Any])?["minutesAsleep"]) else { continue }
            let main = ((s["metadata"] as? [String: Any])?["mainSleep"] as? Bool) ?? false
            let k = dayKey(end, calendar: calendar)
            if let cur = best[k] {
                if (main && !cur.main) || (main == cur.main && mins > cur.min) { best[k] = (mins, main) }
            } else {
                best[k] = (mins, main)
            }
        }
        return (best.mapValues(\.min), nextToken(o))
    }

    /// Daglige værdier, fx dailyRestingHeartRate.beatsPerMinute.
    static func parseDaily(_ data: Data, object: String, field: String) -> (values: [String: Double], next: String?) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([:], nil) }
        var out: [String: Double] = [:]
        for p in (o["dataPoints"] as? [Any]) ?? [] {
            guard let dp = p as? [String: Any], let d = dp[object] as? [String: Any],
                  let date = d["date"] as? [String: Any],
                  let y = int(date["year"]), let m = int(date["month"]), let day = int(date["day"]),
                  let v = dbl(d[field]) else { continue }
            out[String(format: "%04d-%02d-%02d", y, m, day)] = v
        }
        return (out, nextToken(o))
    }

    /// Svaret fra dataPoints:dailyRollUp: én værdi per dag. Feltnavnene i værdien er ikke fuldt dokumenteret
    /// (fx count_sum/countSum), så den første tal-værdi, hvis navn indeholder et af `prefer`, bruges, ellers den første.
    static func parseDailyRollup(_ data: Data, object: String, prefer: [String]) -> (values: [String: Double], next: String?) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([:], nil) }
        var out: [String: Double] = [:]
        for p in (o["rollupDataPoints"] as? [Any]) ?? [] {
            guard let dp = p as? [String: Any], let start = dp["civilStartTime"] as? [String: Any],
                  let date = start["date"] as? [String: Any],
                  let y = int(date["year"]), let m = int(date["month"]), let day = int(date["day"]),
                  let v = dp[object] as? [String: Any] else { continue }
            let nums = v.compactMap { k, x in dbl(x).map { (k.lowercased(), $0) } }.sorted { $0.0 < $1.0 }
            let pick = nums.first { n in prefer.contains { n.0.contains($0) } } ?? nums.first
            if let pick { out[String(format: "%04d-%02d-%02d", y, m, day)] = pick.1 }
        }
        return (out, nextToken(o))
    }

    private static func nextToken(_ o: [String: Any]) -> String? {
        guard let t = o["nextPageToken"] as? String, !t.isEmpty else { return nil }
        return t
    }

    static func parseTime(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    private static func dbl(_ a: Any?) -> Double? {
        if let n = a as? NSNumber { return n.doubleValue }
        if let s = a as? String { return Double(s) }
        return nil
    }

    private static func int(_ a: Any?) -> Int? {
        guard let v = dbl(a), v.isFinite else { return nil }
        return Int(v.rounded())
    }
}
