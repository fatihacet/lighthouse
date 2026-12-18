import Foundation

/// A URL with a `{query}` placeholder behind a keyword, like Alfred's custom web searches
/// and Raycast's quicklinks. Also used as a fallback when the root search finds nothing.
public final class QuicklinkExtension: LighthouseExtension {
    public let link: LighthouseConfig.Quicklink

    public var id: String { "quicklink:\(link.id)" }
    public var name: String { link.title }
    public var keyword: String? { link.keyword.isEmpty ? nil : link.keyword }
    public var icon: ResultIcon { ResultIcon.fromConfig(link.icon, fallback: .symbol("globe")) }
    public var placeholder: String { "Search \(link.title)" }
    public var entrySubtitle: String { "Type \"\(link.keyword) <query>\" · \(link.url)" }

    public init(link: LighthouseConfig.Quicklink) {
        self.link = link
    }

    public func url(for query: String) -> URL? {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: Self.queryAllowed) ?? query
        return URL(string: link.url.replacingOccurrences(of: "{query}", with: encoded))
    }

    public func results(for query: String, context: SearchContext) -> [ResultItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard let url = url(for: trimmed) else { return [] }
        return [ResultItem(
            id: id,
            title: trimmed.isEmpty ? link.title : "Search \(link.title) for \"\(trimmed)\"",
            subtitle: url.absoluteString,
            icon: icon,
            action: .open(url),
            alternateAction: .copy(url.absoluteString)
        )]
    }

    /// Unreserved characters only, so "&", "=", "+" and "#" in a query are encoded.
    private static let queryAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()
}
