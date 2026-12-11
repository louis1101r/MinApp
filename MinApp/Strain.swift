import Foundation

// Strain ud fra pulsen hele dagen (Fitbit Air via Google Health). Edwards' TRIMP: minutter i
// pulszoner vægtet efter zonen (50–60 % af maks-puls ×1, 60–70 % ×2, 70–80 % ×3, 80–90 % ×4,
// 90–100 % ×5). Pulsen gemmes som et histogram per dag (minutter per slag/min), så strain kan
// regnes om, når maks-pulsen ændrer sig. Kun Foundation, så den kan testes lokalt.

enum Strain {
    static let minBpm = 30
    static let maxBpm = 220
    /// En dag tæller med i dit normale niveau, når der er puls for mindst så mange minutter.
    static let fullDayMinutes = 600

    static func emptyHist() -> [Int] {
        [Int](repeating: 0, count: maxBpm - minBpm + 1)
    }

    /// Den højeste puls, der er målt i mindst 2 minutter. nil under 120 (for lidt data).
    static func hrMax(_ hist: [String: [Int]]) -> Double? {
        var top = 0
        for h in hist.values {
            for (i, c) in h.enumerated() where c >= 2 {
                top = max(top, i + minBpm)
            }
        }
        return top >= 120 ? Double(top) : nil
    }

    static func trimp(_ h: [Int], hrMax: Double) -> Double {
        var s = 0.0
        for (i, c) in h.enumerated() where c > 0 {
            let p = Double(i + minBpm) / hrMax
            let w: Double = p >= 0.9 ? 5 : p >= 0.8 ? 4 : p >= 0.7 ? 3 : p >= 0.6 ? 2 : p >= 0.5 ? 1 : 0
            s += Double(c) * w
        }
        return s
    }

    /// Puls-delen af strain, kalibreret mod Bevel: kun minutter over zone 1 (over 60 % af maks), så
    /// almindelig gang tælles af skridtene i stedet. Point per minut = 0,35 × (zone − 1).
    static let perZoneMinute = 0.35

    static func cardio(_ h: [Int], hrMax: Double) -> Double {
        var s = 0.0
        for (i, c) in h.enumerated() where c > 0 {
            let p = Double(i + minBpm) / hrMax
            let w: Double = p >= 0.9 ? 4 : p >= 0.8 ? 3 : p >= 0.7 ? 2 : p >= 0.6 ? 1 : 0
            s += Double(c) * w * perZoneMinute
        }
        return s
    }

    static func minutes(_ h: [Int]) -> Int {
        h.reduce(0, +)
    }

    /// Strain per dag og de dage, hvor båndet er båret det meste af dagen.
    static func daily(_ hist: [String: [Int]], hrMax: Double) -> (load: [String: Double], full: Set<String>) {
        var load: [String: Double] = [:]
        var full = Set<String>()
        for (k, h) in hist {
            load[k] = cardio(h, hrMax: hrMax)
            if minutes(h) >= fullDayMinutes { full.insert(k) }
        }
        return (load, full)
    }

    // MARK: - muskler og skridt (som Bevel: styrke tæller, selv når pulsen ikke stiger)

    // Kalibreret mod Bevel (8.–11. dec. 2026): strain % = 100 × (1 − e^(−point/100)). En dag uden træning
    // med 12.800 skridt gav 21 %, og en styrketræning på 30–37 min lagde 13–22 point til.
    /// Et hårdt sæt (0 i tanken) i en stor muskelgruppe giver så mange point.
    static let perSet = 1.0
    /// Store grupper (Bryst, Ryg, Ben) belaster mere end små.
    static let bigFactor = 1.25
    static let smallFactor = 0.8
    /// Skridt og hverdagsaktivitet: 1.000 skridt = 1,9 point.
    static let perStep = 0.0019

    /// Hvor hårdt et sæt er: reps i tanken (0 → 1, 1 → 0,88, 2 → 0,76 … mindst 0,4) og hvor tungt
    /// (få gentagelser = tæt på maks: ≤ 6 reps × 1,1, over 12 reps × 0,9).
    static func setEffort(rir: Double, reps: Double = 10) -> Double {
        let heavy = reps <= 6 ? 1.1 : reps > 12 ? 0.9 : 1.0
        return max(0.4, 1 - 0.12 * max(rir, 0)) * heavy
    }

    /// Muskel-strain per dag ud fra de loggede sæt.
    static func muscle(_ logs: [LogRecord], isBig: (String) -> Bool, calendar: Calendar = .current) -> [String: Double] {
        var out: [String: Double] = [:]
        for l in logs {
            let k = Readiness.dayKey(Date(timeIntervalSince1970: l.ts / 1000), calendar: calendar)
            for e in l.entries {
                let f = isBig(e.ex) ? bigFactor : smallFactor
                for s in e.sets {
                    out[k, default: 0] += perSet * f * setEffort(rir: s.rir, reps: s.r)
                }
            }
        }
        return out
    }

    /// Dagens samlede strain: puls + muskler + skridt. Kun dage med puls tæller.
    static func combine(hr: [String: Double], muscle: [String: Double], steps: [String: Double]?) -> [String: Double] {
        var out = hr
        for (k, v) in hr {
            out[k] = v + (muscle[k] ?? 0) + (steps?[k] ?? 0) * perStep
        }
        return out
    }

    // MARK: - læsning af heart-rate:rollUp (60 s-vinduer)

    struct Page {
        var next: String?
        /// Antal vinduer i svaret, og hvor mange der gav en puls.
        var points: Int
        var used: Int
        /// Feltnavnene i heartRate, til fejlbeskeden hvis formatet er ukendt.
        var keys: [String]
    }

    static func parseRollup(_ data: Data, calendar: Calendar, into hist: inout [String: [Int]]) -> Page {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Page(next: nil, points: 0, used: 0, keys: [])
        }
        var points = 0
        var used = 0
        var keys: [String] = []
        for p in (o["rollupDataPoints"] as? [Any]) ?? [] {
            guard let dp = p as? [String: Any] else { continue }
            points += 1
            guard let hr = dp["heartRate"] as? [String: Any] else { continue }
            if keys.isEmpty { keys = hr.keys.sorted() }
            guard let s = dp["startTime"] as? String, let t = Readiness.parseTime(s),
                  let bpm = average(hr) else { continue }
            let b = Int(bpm.rounded())
            guard b >= minBpm, b <= maxBpm else { continue }
            let k = Readiness.dayKey(t, calendar: calendar)
            var h = hist[k] ?? emptyHist()
            h[b - minBpm] += 1
            hist[k] = h
            used += 1
        }
        var next: String?
        if let t = o["nextPageToken"] as? String, !t.isEmpty { next = t }
        return Page(next: next, points: points, used: used, keys: keys)
    }

    /// Gennemsnitspulsen i et vindue. Feltnavnene i HeartRateRollupValue er ikke dokumenteret
    /// (de følger {felt}{Aggregering}, fx beatsPerMinuteAvg), så gennemsnit foretrækkes, ellers
    /// midten af min og maks.
    static func average(_ o: [String: Any]) -> Double? {
        let keys = o.keys.sorted()
        for k in keys {
            let l = k.lowercased()
            if l.hasSuffix("avg") || l.hasSuffix("mean") || l.hasSuffix("average"), let v = num(o[k]) { return v }
        }
        let mx = keys.first { $0.lowercased().hasSuffix("max") }.flatMap { num(o[$0]) }
        let mn = keys.first { $0.lowercased().hasSuffix("min") }.flatMap { num(o[$0]) }
        if let a = mx, let b = mn { return (a + b) / 2 }
        if let v = mx ?? mn { return v }
        return o.count == 1 ? num(o.values.first) : nil
    }

    private static func num(_ a: Any?) -> Double? {
        if let n = a as? NSNumber { return n.doubleValue }
        if let s = a as? String { return Double(s) }
        return nil
    }
}
