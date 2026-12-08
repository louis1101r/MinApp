import Foundation

// Belastning (strain) per dag kommer fra pulsen (Strain.swift). Her: ugeoverblik med monotoni og
// strain (Foster 1998: monotoni = gennemsnitlig dagsbelastning ÷ spredning over 7 dage, strain =
// ugebelastning × monotoni) og dagens mål ud fra dit normale niveau og din parathed.
// Kun Foundation, så den kan testes lokalt.

enum Load {
    struct Week: Hashable, Sendable {
        /// Belastning per dag de sidste 7 dage, ældste først (i dag sidst).
        var daily: [Double]
        var total: Double
        var monotony: Double?
        var strain: Double?
        /// Gennemsnitlig ugebelastning i de 3 forrige uger. nil uden nok pulsdata.
        var previousAvg: Double?
        /// Om der er pulsdata at regne belastning ud fra.
        var hasPulse: Bool
        /// Sæt per muskelgruppe de sidste 7 dage (fra træningerne).
        var setsPerGroup: [String: Int]

        var change: Double? {
            guard let p = previousAvg, p > 0 else { return nil }
            return (total - p) / p * 100
        }
    }

    private static func key(_ back: Int, _ today: Date, _ calendar: Calendar) -> String {
        Readiness.dayKey(calendar.date(byAdding: .day, value: -back, to: today) ?? today, calendar: calendar)
    }

    static func week(_ daily: [String: Double], hasPulse: Bool, logs: [LogRecord], now: Date,
                     calendar: Calendar = .current, EX: ExLookup) -> Week {
        let today = calendar.startOfDay(for: now)
        let week = (0..<7).reversed().map { daily[key($0, today, calendar)] ?? 0 }
        let total = week.reduce(0, +)
        let mean = total / 7
        let sd = (week.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / 7).squareRoot()
        let monotony: Double? = total > 0 && sd > 0 ? mean / sd : nil

        // De 3 forrige uger sammenlignes kun, når der er puls for de fleste af dagene.
        let prevKeys = (7..<28).map { key($0, today, calendar) }
        let prevDays = prevKeys.filter { daily[$0] != nil }.count
        let previousAvg: Double? = prevDays >= 14 ? prevKeys.reduce(0) { $0 + (daily[$1] ?? 0) } / 3 : nil

        var sets: [String: Int] = [:]
        for l in logs {
            let d = calendar.startOfDay(for: Date(timeIntervalSince1970: l.ts / 1000))
            guard let i = calendar.dateComponents([.day], from: d, to: today).day, i >= 0, i < 7 else { continue }
            for e in l.entries where !e.sets.isEmpty {
                sets[Logic.tgOf(e.ex, EX), default: 0] += e.sets.count
            }
        }

        return Week(daily: week, total: total, monotony: monotony, strain: monotony.map { total * $0 },
                    previousAvg: previousAvg, hasPulse: hasPulse, setsPerGroup: sets)
    }

    // MARK: - i dag mod dagens mål (forsiden)

    struct Today: Hashable, Sendable {
        var value: Double
        /// Din normale dag: gennemsnittet af de sidste 28 dage med båndet på det meste af dagen.
        var baseline: Double?
        /// Parathed skalerer målet.
        var factor: Double

        /// Dagens strain på en skala fra 0 til 100 %, der aldrig når 100: 100 × (1 − 2^(−belastning ÷ normal dag)).
        /// En normal dag er 50 %, en dobbelt så hård dag 75 %, en tre gange så hård 87,5 %.
        var percent: Double? {
            guard let b = baseline, b > 0 else { return nil }
            return Self.scale(value / b)
        }

        static func scale(_ ratio: Double) -> Double {
            // Loft på 99, så en ekstrem dag ikke rundes op til 100 %.
            min(99, 100 * (1 - pow(2, -max(ratio, 0))))
        }

        /// Målet vises som et interval (± 15 %), som Bevel gør: mere realistisk end ét præcist tal.
        static let band = 0.15

        /// Dagens mål på samme skala: din normale dag × parathed ± 15 %.
        var range: (low: Double, high: Double)? {
            guard baseline != nil else { return nil }
            return (Self.scale(factor * (1 - Self.band)), Self.scale(factor * (1 + Self.band)))
        }
    }

    /// Kræver mindst 7 hele dage med puls de sidste 28 dage, før der er et normalt niveau.
    static func today(_ daily: [String: Double], full: Set<String>, readiness: Double?, now: Date,
                      calendar: Calendar = .current) -> Today {
        let today = calendar.startOfDay(for: now)
        let past = (1...28).map { key($0, today, calendar) }.filter { full.contains($0) }.compactMap { daily[$0] }
        let baseline: Double? = past.count >= 7 ? past.reduce(0, +) / Double(past.count) : nil
        return Today(value: daily[key(0, today, calendar)] ?? 0, baseline: baseline,
                     factor: targetFactor(readiness: readiness))
    }

    /// Parathed (0–100 %) skalerer dagens mål: 0 % → 0,7, 50 % → 1,0, 100 % → 1,3. Uden parathed: 1.
    static func targetFactor(readiness: Double?) -> Double {
        guard let r = readiness else { return 1 }
        return 0.7 + 0.6 * min(max(r, 0), 100) / 100
    }
}
