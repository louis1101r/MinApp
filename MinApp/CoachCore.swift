import Foundation

// Den rene del af AI-coachen: kroppen til Claude API (Messages), svaret, "HUSK:"-linjer og
// morgenbeskeden. Kun Foundation, så den kan testes lokalt.

enum CoachCore {
    static let model = "claude-opus-5-5"
    static let apiVersion = "2026-10-21"
    /// Hvis modellen afviser et svar af sikkerhedshensyn, prøver API'et selv en anden model ("fallbacks": "default").
    static let fallbackBeta = "server-side-fallback-2026-07-01"
    static let url = URL(string: "https://api.anthropic.com/v1/messages")!

    struct Turn: Codable, Hashable, Sendable {
        var role: String
        var text: String
    }

    /// De seneste beskeder: starter med brugeren, og to i træk fra samme rolle lægges sammen.
    /// Kun tekst sendes tilbage (ingen tænkeblokke), så systemteksten frit kan ændre sig med nye data.
    static func window(_ turns: [Turn], max: Int) -> [Turn] {
        var out: [Turn] = []
        for t in turns.suffix(max) where !t.text.isEmpty {
            if out.isEmpty && t.role != "user" { continue }
            if let last = out.last, last.role == t.role {
                out[out.count - 1].text += "\n\n" + t.text
            } else {
                out.append(t)
            }
        }
        return out
    }

    static func body(system: String, turns: [Turn], effort: String, maxTokens: Int) -> [String: Any] {
        [
            "model": model,
            "max_tokens": maxTokens,
            "system": system,
            "messages": turns.map { ["role": $0.role, "content": $0.text] },
            "output_config": ["effort": effort],
            "fallbacks": "default",
        ]
    }

    enum Reply: Equatable {
        case text(String)
        case refusal
        case failure(String)
    }

    static func parse(_ data: Data, status: Int) -> Reply {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if status != 200 {
            let msg = ((obj?["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \(status)"
            switch status {
            case 401: return .failure("API-nøglen virker ikke. Tjek den under Program.")
            case 402, 403: return .failure("Kontoen hos Anthropic kan ikke bruges lige nu: " + msg)
            case 429: return .failure("For mange forespørgsler. Prøv igen om lidt.")
            case 529, 500...599: return .failure("Claude er overbelastet. Prøv igen om lidt.")
            default: return .failure(msg)
            }
        }
        guard let obj else { return .failure("Uventet svar fra Claude.") }
        if obj["stop_reason"] as? String == "refusal" { return .refusal }
        let blocks = obj["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .failure("Tomt svar fra Claude.") : .text(text)
    }

    /// Fjerner linjer, der starter med "HUSK:", og returnerer dem som forslag.
    static func splitFacts(_ text: String) -> (text: String, facts: [String]) {
        var keep: [String] = []
        var facts: [String] = []
        for line in text.components(separatedBy: "\n") {
            var t = line.trimmingCharacters(in: .whitespaces)
            for prefix in ["- ", "* ", "**"] where t.hasPrefix(prefix) { t.removeFirst(prefix.count) }
            if t.uppercased().hasPrefix("HUSK:") {
                let f = t.dropFirst(5).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*")))
                if !f.isEmpty { facts.append(f) }
            } else {
                keep.append(line)
            }
        }
        return (keep.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), facts)
    }

    /// Morgenbeskeden uden AI: søvn, parathed og dagens træning.
    static func morningText(sleepMin: Int?, sleepPct: Double?, readiness: Double?, groups: [String],
                            target: (low: Double, high: Double)?) -> String {
        var parts: [String] = []
        if let m = sleepMin {
            var s = "Du sov \(m / 60) t \(m % 60) min"
            if let p = sleepPct { s += " (\(Int(p.rounded())) % af din normale nat)" }
            parts.append(s + ".")
        }
        if let r = readiness {
            let word = r >= 65 ? "klar til en hård dag" : r >= 40 ? "på dit normale niveau" : "lidt træt, så tag den roligt"
            parts.append("Parathed \(Int(r.rounded())) %: \(word).")
        }
        if !groups.isEmpty {
            var s = "I dag: " + groups.joined(separator: " + ")
            if let t = target { s += ", og gå efter \(Int(t.low.rounded()))–\(Int(t.high.rounded())) % strain" }
            parts.append(s + ".")
        }
        return parts.isEmpty ? "God morgen. Åbn appen for at se dagens træning." : parts.joined(separator: " ")
    }
}
