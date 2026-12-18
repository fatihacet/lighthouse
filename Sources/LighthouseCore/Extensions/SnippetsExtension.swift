import Foundation

/// Lists the text-expander snippets so they can also be found and inserted by name.
public final class SnippetsExtension: LighthouseExtension {
    public let id = "snippets"
    public let name = "Snippets"
    public let keyword: String?
    public var icon: ResultIcon { .symbol("text.badge.plus") }

    private let config: LighthouseConfig.Snippets

    public init(config: LighthouseConfig.Snippets) {
        self.config = config
        self.keyword = config.keyword.isEmpty ? nil : config.keyword
    }

    public func results(for query: String, context: SearchContext) -> [ResultItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return config.items.enumerated().compactMap { index, snippet -> ResultItem? in
            var score = 0
            if !trimmed.isEmpty {
                let names = [snippet.name, snippet.trigger].compactMap { $0 }
                let nameScore = FuzzyMatcher.bestScore(trimmed, names)
                let bodyScore = snippet.expansion.localizedCaseInsensitiveContains(trimmed) ? 450 : nil
                guard let best = [nameScore, bodyScore].compactMap({ $0 }).max(), best >= 300 else { return nil }
                score = best
            }
            let rendered = SnippetRenderer.render(snippet.expansion)
            return ResultItem(
                id: "snippet:\(index)",
                title: snippet.name ?? snippet.trigger,
                subtitle: "\(snippet.trigger)  →  \(TextFormatting.singleLine(rendered.text, limit: 120))",
                icon: .symbol("text.quote"),
                action: .insert(InsertRequest(
                    text: rendered.text, method: config.insertMethod, cursorOffset: rendered.cursorOffset
                )),
                alternateAction: .copy(rendered.text),
                preview: snippet.expansion,
                score: score
            )
        }
        .enumerated()
        .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
        .map(\.element)
    }
}
