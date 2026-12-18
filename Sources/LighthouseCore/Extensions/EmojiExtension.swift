import Foundation

/// Emoji picker: search by name or alias; ↩ inserts, ⌘↩ copies. Recently used come first.
public final class EmojiExtension: LighthouseExtension {
    public let id = "emoji"
    public let name = "Emoji"
    public let keyword: String?
    public var icon: ResultIcon { .text("😀") }
    public var placeholder: String { "Search emoji" }

    private let config: LighthouseConfig.Emoji
    private let usage: UsageStore

    public init(config: LighthouseConfig.Emoji, usage: UsageStore) {
        self.config = config
        self.usage = usage
        self.keyword = config.keyword.isEmpty ? nil : config.keyword
    }

    public func results(for query: String, context: SearchContext) -> [ResultItem] {
        let matches = EmojiCatalog.search(query)
        var ranked: [(entry: EmojiEntry, score: Int)]
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            // Recently used first, then the catalog order.
            let recent = usage.recentKeys(prefix: "emoji:", limit: 24).map { String($0.dropFirst("emoji:".count)) }
            let byEmoji = Dictionary(matches.map { ($0.entry.emoji, $0) }, uniquingKeysWith: { first, _ in first })
            let recentEntries = recent.compactMap { byEmoji[$0] }
            let recentSet = Set(recent)
            ranked = recentEntries + matches.filter { !recentSet.contains($0.entry.emoji) }
        } else {
            ranked = matches.map { ($0.entry, $0.score + usage.boost("emoji:\($0.entry.emoji)") / 5) }
            ranked = ranked.enumerated()
                .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
                .map(\.element)
        }
        return ranked.prefix(300).map { entry, score in
            let key = "emoji:\(entry.emoji)"
            return ResultItem(
                id: key,
                title: entry.name.prefix(1).uppercased() + entry.name.dropFirst(),
                subtitle: entry.keywords.isEmpty ? nil : entry.keywords.joined(separator: ", "),
                icon: .text(entry.emoji),
                action: .insert(InsertRequest(text: entry.emoji, method: config.insertMethod)),
                alternateAction: .copy(entry.emoji),
                score: score,
                onPerform: { [usage] in usage.record(key) }
            )
        }
    }
}
