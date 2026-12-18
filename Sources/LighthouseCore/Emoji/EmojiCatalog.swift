import Foundation

public struct EmojiEntry: Equatable, Sendable {
    public let emoji: String
    /// Lowercased Unicode name, e.g. "face with tears of joy".
    public let name: String
    /// Short aliases people actually search for ("joy", "lol").
    public let keywords: [String]
}

/// Emoji built from the Unicode data that ships with Swift, so there is no data file to keep
/// up to date: single-code-point emoji plus country flags. Sequences joined with ZWJ
/// (👨‍💻, 🏳️‍🌈) and skin-tone variants are not included.
public enum EmojiCatalog {
    public static let all: [EmojiEntry] = build()

    /// Smileys and people first, then the rest, roughly in the order of the system picker.
    private static let ranges: [ClosedRange<UInt32>] = [
        0x1F600...0x1F64F, // emoticons
        0x1F910...0x1F92F, 0x1F970...0x1F97F, 0x1F9D0...0x1F9FF, // more faces and people
        0x1F440...0x1F4FF, // body parts, people, objects
        0x1F900...0x1F90F, 0x1F930...0x1F96F, 0x1F980...0x1F9CF, // supplemental symbols
        0x1FA70...0x1FAFF, // symbols and pictographs extended-A
        0x1F300...0x1F43F, // nature, food, places, activities
        0x1F500...0x1F5FF,
        0x1F680...0x1F6FF, // transport
        0x2600...0x27BF, // miscellaneous symbols, dingbats
        0x2300...0x23FF, 0x2B00...0x2BFF, 0x2190...0x21FF, 0x25A0...0x25FF, 0x2900...0x297F,
        0x1F004...0x1F0FF, 0x1F170...0x1F1FF, 0x1F200...0x1F2FF,
        0x203C...0x203C, 0x2049...0x2049, 0x2122...0x2122, 0x2139...0x2139,
        0x3030...0x3030, 0x303D...0x303D, 0x3297...0x3297, 0x3299...0x3299,
        0x00A9...0x00A9, 0x00AE...0x00AE,
    ]

    private static let aliases: [String: [String]] = [
        "😀": ["smile", "happy"], "😃": ["smile", "happy"], "😄": ["smile", "happy"], "😁": ["grin"],
        "😆": ["laugh", "lol"], "😅": ["sweat", "phew"], "😂": ["joy", "lol", "laugh"], "🤣": ["rofl", "lol"],
        "🙂": ["smile"], "😉": ["wink"], "😊": ["blush", "smile"], "😍": ["love", "heart eyes"],
        "😘": ["kiss"], "😎": ["cool", "sunglasses"], "🤔": ["think", "hmm"], "😐": ["meh", "neutral"],
        "🙄": ["eyeroll"], "😢": ["cry", "sad"], "😭": ["sob", "cry"], "😡": ["angry", "mad"],
        "😱": ["scream", "shock"], "🥳": ["party", "celebrate"], "🤯": ["mind blown"], "😴": ["sleep"],
        "🤷": ["shrug"], "🤦": ["facepalm"], "🙏": ["pray", "thanks", "please"], "👍": ["+1", "thumbsup", "yes", "like"],
        "👎": ["-1", "thumbsdown", "no"], "👌": ["ok"], "👋": ["wave", "hi", "bye"], "👏": ["clap"],
        "💪": ["muscle", "strong"], "👀": ["eyes", "look"], "🎉": ["tada", "party", "celebrate"],
        "❤️": ["heart", "love"], "💯": ["100", "hundred"], "🔥": ["fire", "lit"], "✨": ["sparkles"],
        "✅": ["check", "done", "yes"], "❌": ["x", "no", "wrong"], "⚠️": ["warning"], "🚀": ["rocket", "ship", "launch"],
        "🐛": ["bug"], "💩": ["poop"], "☕": ["coffee"], "🍺": ["beer"], "🤖": ["robot", "bot"],
        "👻": ["ghost"], "💀": ["skull", "dead"], "⭐": ["star"], "💡": ["idea"], "🙈": ["see no evil"],
        "👉": ["point right"], "👈": ["point left"], "☝️": ["point up"], "👇": ["point down"],
    ]

    private static func build() -> [EmojiEntry] {
        var entries: [EmojiEntry] = []
        var seen = Set<String>()
        for range in ranges {
            for value in range {
                guard let scalar = Unicode.Scalar(value) else { continue }
                let properties = scalar.properties
                guard properties.isEmoji, !properties.isEmojiModifier,
                      !(0x1F1E6...0x1F1FF).contains(value), // regional indicators, used for flags below
                      let name = properties.name, !name.hasPrefix("EMOJI COMPONENT")
                else { continue }
                // Text-default symbols such as ❤ (U+2764) need VS16 to render as emoji.
                var emoji = String(scalar)
                if !properties.isEmojiPresentation { emoji.unicodeScalars.append("\u{FE0F}") }
                guard seen.insert(emoji).inserted else { continue }
                let keywords = aliases[emoji] ?? aliases[String(scalar)] ?? []
                entries.append(EmojiEntry(emoji: emoji, name: name.lowercased(), keywords: keywords))
            }
        }
        entries.append(contentsOf: flags())
        return entries
    }

    private static func flags() -> [EmojiEntry] {
        let english = Locale(identifier: "en_US")
        let local = Locale.current
        return Locale.Region.isoRegions.compactMap { region -> EmojiEntry? in
            let code = region.identifier
            guard code.count == 2, code.unicodeScalars.allSatisfy({ (65...90).contains($0.value) }),
                  let name = english.localizedString(forRegionCode: code)
            else { return nil }
            var flag = ""
            for scalar in code.unicodeScalars {
                flag.unicodeScalars.append(Unicode.Scalar(0x1F1E6 + scalar.value - 65)!)
            }
            var keywords = [code.lowercased()]
            if let localName = local.localizedString(forRegionCode: code), localName != name {
                keywords.append(localName.lowercased())
            }
            return EmojiEntry(emoji: flag, name: "flag: \(name.lowercased())", keywords: keywords)
        }
        .sorted { $0.name < $1.name }
    }

    /// Ranked matches: name or alias word prefixes first, then looser matches.
    public static func search(_ query: String, in entries: [EmojiEntry] = all) -> [(entry: EmojiEntry, score: Int)] {
        let query = query.trimmingCharacters(in: .whitespaces)
        if query.isEmpty { return entries.map { ($0, 0) } }
        return entries.compactMap { entry in
            let aliasScore = entry.keywords.compactMap { FuzzyMatcher.score(query, $0) }.max().map { $0 + 20 }
            let nameScore = FuzzyMatcher.score(query, entry.name)
            guard let score = [aliasScore, nameScore].compactMap({ $0 }).max(), score >= 500 else { return nil }
            return (entry, score)
        }
        .enumerated()
        .sorted { lhs, rhs in
            lhs.element.score != rhs.element.score ? lhs.element.score > rhs.element.score : lhs.offset < rhs.offset
        }
        .map(\.element)
    }
}
