import Foundation

// Fit Score: ét tal for dagen ud fra parathed (50 %), søvn (30 %) og balance i ugens belastning (20 %).
// Mangler en del, fordeles vægten på de andre. Kun Foundation, så den kan testes lokalt.

enum FitScore {
    struct Result: Hashable, Sendable {
        var score: Double
        var readiness: Double?
        var sleep: Double?
        var balance: Double?
    }

    /// Søvn: din normale nat (100 %) eller mere giver 100.
    static func sleepScore(_ percent: Double?) -> Double? {
        percent.map { min(max($0, 0), 100) }
    }

    /// Ugens belastning mod de 3 forrige uger: 80–130 % er i balance (100), længere væk trækker ned.
    static func balanceScore(_ ratio: Double?) -> Double? {
        guard let r = ratio, r >= 0 else { return nil }
        let dist = r < 0.8 ? 0.8 - r : r > 1.3 ? r - 1.3 : 0
        return max(0, 100 - 200 * dist)
    }

    /// Kræver parathed eller søvn.
    static func compute(readiness: Double?, sleepPercent: Double?, weekRatio: Double?) -> Result? {
        let r = readiness.map { min(max($0, 0), 100) }
        let s = sleepScore(sleepPercent)
        let b = balanceScore(weekRatio)
        guard r != nil || s != nil else { return nil }
        let parts = [(r, 0.5), (s, 0.3), (b, 0.2)].compactMap { v, w in v.map { ($0, w) } }
        let total = parts.reduce(0) { $0 + $1.1 }
        let score = parts.reduce(0) { $0 + $1.0 * $1.1 } / total
        return Result(score: score, readiness: r, sleep: s, balance: b)
    }
}
