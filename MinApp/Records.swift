import Foundation

// Personlige rekorder: bedste estimerede 1RM per øvelse (samme e1rm som kurverne i Udvikling).
// Kun Foundation, så den kan testes lokalt.

enum Records {
    /// Bedste løft i en øvelse.
    struct Best: Hashable, Sendable {
        var ex: String
        var e1: Double
        var set: LogSet
        var date: String
    }

    /// En ny rekord fra en træning.
    struct Hit: Hashable, Sendable, Identifiable {
        var ex: String
        var name: String
        var e1: Double
        var previous: Double
        var set: LogSet
        var id: String { ex }
    }

    /// Bedste række per øvelse, højeste 1RM først.
    static func table(_ stats: [String: [StatRow]]) -> [Best] {
        stats.compactMap { ex, rows -> Best? in
            guard let b = rows.max(by: { $0.e1 < $1.e1 }), b.e1 > 0 else { return nil }
            return Best(ex: ex, e1: b.e1, set: b.best, date: b.date)
        }
        .sorted { $0.e1 != $1.e1 ? $0.e1 > $1.e1 : $0.ex < $1.ex }
    }

    /// Øvelser, hvor træningens bedste sæt slår den tidligere bedste 1RM.
    /// Første gang med en øvelse er ikke en rekord.
    static func hits(entries: [LogEntry], previous: (String) -> Double?, name: (String) -> String) -> [Hit] {
        var out: [Hit] = []
        for e in entries where !e.sets.isEmpty {
            guard let prev = previous(e.ex), prev > 0 else { continue }
            var best = e.sets[0]
            var be = e1rm(best.w, best.r, best.rir)
            for s in e.sets.dropFirst() {
                let v = e1rm(s.w, s.r, s.rir)
                if v > be { be = v; best = s }
            }
            if be > prev + 0.05 {
                out.append(Hit(ex: e.ex, name: name(e.ex), e1: be, previous: prev, set: best))
            }
        }
        return out
    }
}
