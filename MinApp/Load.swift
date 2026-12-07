import Foundation

// Træningsbelastning med session-RPE (Foster 2001): hvor hård træningen var (1–10) × minutter.
// Monotoni og strain (Foster 1998): monotoni = gennemsnitlig dagsbelastning ÷ spredning over 7 dage,
// strain = ugebelastning × monotoni. Kun Foundation, så den kan testes lokalt.

enum Load {
    /// Ordene på CR-10-skalaen, som session-RPE bruger.
    static func label(_ rpe: Int) -> String {
        switch rpe {
        case ...0: return "Hvile"
        case 1: return "Meget let"
        case 2: return "Let"
        case 3: return "Moderat"
        case 4: return "Lidt hård"
        case 5, 6: return "Hård"
        case 7, 8, 9: return "Meget hård"
        default: return "Maksimal"
        }
    }

    /// Belastning for én træning i point. nil, hvis karakter eller varighed mangler.
    static func session(rpe: Int?, dur: Int?) -> Double? {
        guard let rpe, let dur, rpe >= 0, dur > 0 else { return nil }
        return Double(rpe) * Double(dur) / 60
    }

    struct Week: Hashable, Sendable {
        /// Belastning per dag de sidste 7 dage, ældste først (i dag sidst).
        var daily: [Double]
        var total: Double
        /// Gennemsnit ÷ standardafvigelse af de 7 dage. nil, hvis den ikke kan regnes.
        var monotony: Double?
        var strain: Double?
        /// Gennemsnitlig ugebelastning i de 3 forrige uger (dag 8–28). nil før 4 ugers data.
        var previousAvg: Double?
        /// Træninger de sidste 7 dage uden karakter. De tæller ikke med i belastningen.
        var unrated: Int
        /// Sæt per muskelgruppe de sidste 7 dage.
        var setsPerGroup: [String: Int]

        /// Ændring i procent mod de 3 forrige uger.
        var change: Double? {
            guard let p = previousAvg, p > 0 else { return nil }
            return (total - p) / p * 100
        }
    }

    static func week(_ logs: [LogRecord], now: Date, calendar: Calendar = .current, EX: ExLookup) -> Week {
        let today = calendar.startOfDay(for: now)
        // 0 = i dag, 1 = i går, ...
        func daysAgo(_ ts: Double) -> Int? {
            let d = calendar.startOfDay(for: Date(timeIntervalSince1970: ts / 1000))
            return calendar.dateComponents([.day], from: d, to: today).day
        }

        var days = [Double](repeating: 0, count: 28)
        var unrated = 0
        var sets: [String: Int] = [:]
        for l in logs {
            guard let i = daysAgo(l.ts), i >= 0, i < 28 else { continue }
            let trained = l.entries.contains { !$0.sets.isEmpty }
            if let v = session(rpe: l.rpe, dur: l.dur) {
                days[i] += v
            } else if i < 7 && trained {
                unrated += 1
            }
            if i < 7 {
                for e in l.entries where !e.sets.isEmpty {
                    sets[Logic.tgOf(e.ex, EX), default: 0] += e.sets.count
                }
            }
        }

        let week = Array(days[0..<7].reversed())
        let total = week.reduce(0, +)
        let mean = total / 7
        let sd = (week.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / 7).squareRoot()
        let monotony: Double? = total > 0 && sd > 0 ? mean / sd : nil

        // De forrige uger sammenlignes kun, når loggen går mindst 4 uger tilbage,
        // ellers ville tomme uger før den første træning trække gennemsnittet ned.
        var previousAvg: Double?
        if let first = logs.map(\.ts).min(), let age = daysAgo(first), age >= 27 {
            previousAvg = days[7..<28].reduce(0, +) / 3
        }

        return Week(
            daily: week,
            total: total,
            monotony: monotony,
            strain: monotony.map { total * $0 },
            previousAvg: previousAvg,
            unrated: unrated,
            setsPerGroup: sets
        )
    }

    // MARK: - i dag mod dagens mål (forsiden)

    struct Today: Hashable, Sendable {
        var load: Double
        /// nil, før der er mindst 3 træningsdage med karakter de sidste 28 dage.
        var target: Double?

        var percent: Double? {
            guard let t = target, t > 0 else { return nil }
            return load / t * 100
        }

        /// Målet vises som et interval (± 15 %), som Bevel gør: mere realistisk end ét præcist tal.
        static let band = 0.15

        var range: (low: Double, high: Double)? {
            guard let t = target else { return nil }
            return (t * (1 - Self.band), t * (1 + Self.band))
        }
    }

    /// Dagens mål = gennemsnitlig belastning på en træningsdag de sidste 28 dage (i dag ikke med) × faktor.
    static func today(_ logs: [LogRecord], now: Date, calendar: Calendar = .current, factor: Double = 1) -> Today {
        let todayStart = calendar.startOfDay(for: now)
        var days = [Double](repeating: 0, count: 29)
        for l in logs {
            guard let v = session(rpe: l.rpe, dur: l.dur) else { continue }
            let d = calendar.startOfDay(for: Date(timeIntervalSince1970: l.ts / 1000))
            guard let i = calendar.dateComponents([.day], from: d, to: todayStart).day, i >= 0, i <= 28 else { continue }
            days[i] += v
        }
        let past = days[1...28].filter { $0 > 0 }
        let target: Double? = past.count >= 3 ? past.reduce(0, +) / Double(past.count) * factor : nil
        return Today(load: days[0], target: target)
    }

    /// Parathed (0–100 %) skalerer dagens mål: 0 % → 0,7, 50 % → 1,0, 100 % → 1,3. Uden parathed: 1.
    static func targetFactor(readiness: Double?) -> Double {
        guard let r = readiness else { return 1 }
        return 0.7 + 0.6 * min(max(r, 0), 100) / 100
    }
}
