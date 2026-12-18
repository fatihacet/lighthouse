import Foundation

/// Ranks how well a query matches a name, Alfred-style: exact > prefix > word initials
/// ("vsc" → Visual Studio Code) > word prefix > substring > scattered letters.
/// Returns nil when the query does not match at all. Case- and diacritic-insensitive.
public enum FuzzyMatcher {
    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public static func score(_ query: String, _ candidate: String) -> Int? {
        let q = normalize(query).trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return 0 }
        let c = normalize(candidate)
        if c == q { return 1000 }
        if c.hasPrefix(q) { return 900 - min(c.count - q.count, 50) }

        let words = splitWords(candidate)
        let initials = String(words.compactMap(\.first))
        if q.count >= 2, !q.contains(" "), initials.hasPrefix(q) {
            return 820 - min(initials.count - q.count, 20)
        }
        if let index = words.firstIndex(where: { $0.hasPrefix(q) }) { return 760 - min(index * 5, 40) }

        let tokens = q.split(separator: " ").map(String.init)
        if tokens.count > 1, tokens.allSatisfy({ token in words.contains { $0.hasPrefix(token) } }) {
            return 700
        }
        if let range = c.range(of: q) {
            return 600 - min(c.distance(from: c.startIndex, to: range.lowerBound), 100)
        }
        return subsequenceScore(q.replacingOccurrences(of: " ", with: ""), c)
    }

    /// Best score across several names for the same thing (e.g. localized and English app names).
    public static func bestScore(_ query: String, _ candidates: [String]) -> Int? {
        candidates.compactMap { score(query, $0) }.max()
    }

    /// Splits on non-alphanumerics and lowercase→uppercase boundaries: "iTerm2 Nightly" →
    /// ["i", "term2", "nightly"], "Visual Studio Code" → ["visual", "studio", "code"].
    static func splitWords(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previousWasLower = false
        for character in text {
            if !(character.isLetter || character.isNumber) {
                if !current.isEmpty { words.append(current) }
                current = ""
                previousWasLower = false
                continue
            }
            if character.isUppercase, previousWasLower, !current.isEmpty {
                words.append(current)
                current = ""
            }
            current.append(character)
            previousWasLower = character.isLowercase
        }
        if !current.isEmpty { words.append(current) }
        return words.map(normalize)
    }

    /// Letters of the query appear in order. Fewer gaps and an earlier start score higher.
    private static func subsequenceScore(_ query: String, _ candidate: String) -> Int? {
        guard !query.isEmpty else { return nil }
        var queryIndex = query.startIndex
        var gaps = 0
        var start: Int?
        var lastMatch: Int?
        for (offset, character) in candidate.enumerated() {
            guard queryIndex < query.endIndex else { break }
            if character == query[queryIndex] {
                if start == nil { start = offset }
                if let lastMatch, offset > lastMatch + 1 { gaps += 1 }
                lastMatch = offset
                queryIndex = query.index(after: queryIndex)
            }
        }
        guard queryIndex == query.endIndex else { return nil }
        return max(100, 400 - gaps * 25 - (start ?? 0) * 3)
    }
}
