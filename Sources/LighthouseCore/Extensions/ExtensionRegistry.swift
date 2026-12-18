import Foundation

/// Routes a query to extensions:
/// - scoped (an extension's hotkey): only that extension answers;
/// - "<keyword> <query>": the extension with that keyword answers;
/// - otherwise the root search: extensions with `includeInRootSearch`, plus an entry for each
///   extension whose name or keyword matches, plus fallback searches when nothing matched.
public final class ExtensionRegistry {
    public let extensions: [LighthouseExtension]
    private let fallbacks: [QuicklinkExtension]
    public let maxRootResults: Int

    public init(extensions: [LighthouseExtension], fallbackIDs: [String] = [], maxRootResults: Int = 50) {
        self.extensions = extensions
        self.fallbacks = fallbackIDs.compactMap { id in
            extensions.lazy.compactMap { $0 as? QuicklinkExtension }.first { $0.link.id == id }
        }
        self.maxRootResults = maxRootResults
    }

    /// Builds the built-in extensions and the ones declared in the config.
    public static func make(
        config: LighthouseConfig, usage: UsageStore, clipboardStore: ClipboardStore?, configDirectory: URL?
    ) -> ExtensionRegistry {
        var extensions: [LighthouseExtension] = [ApplicationsExtension(config: config.applications, usage: usage)]
        if config.clipboard.enabled, let clipboardStore {
            extensions.append(ClipboardExtension(config: config.clipboard, store: clipboardStore))
        }
        if config.snippets.enabled { extensions.append(SnippetsExtension(config: config.snippets)) }
        if config.emoji.enabled { extensions.append(EmojiExtension(config: config.emoji, usage: usage)) }
        if config.systemSettings.enabled {
            extensions.append(SystemSettingsExtension(usage: usage, keyword: config.systemSettings.keyword))
        }
        extensions += config.quicklinks.map { QuicklinkExtension(link: $0) }
        extensions += config.scripts.map { ScriptExtension(command: $0, workingDirectory: configDirectory) }
        return ExtensionRegistry(
            extensions: extensions, fallbackIDs: config.launcher.fallbacks,
            maxRootResults: 50
        )
    }

    public func `extension`(id: String) -> LighthouseExtension? {
        extensions.first { $0.id == id }
    }

    /// The extension a query is addressed to by keyword, and the rest of the query.
    public func keywordTarget(_ query: String) -> (LighthouseExtension, String)? {
        guard let space = query.firstIndex(of: " ") else { return nil }
        let keyword = query[..<space].lowercased()
        guard let target = extensions.first(where: { $0.keyword?.lowercased() == keyword }) else { return nil }
        return (target, String(query[query.index(after: space)...]))
    }

    public func search(
        _ rawQuery: String, scope: String? = nil, isCancelled: @escaping () -> Bool = { false }
    ) -> [ResultItem] {
        let query = String(rawQuery.drop { $0 == " " })

        if let scope, let target = self.extension(id: scope) {
            return tagged(target.results(for: query, context: SearchContext(scoped: true, isCancelled: isCancelled)), target)
        }
        if let (target, rest) = keywordTarget(query) {
            return tagged(target.results(for: rest, context: SearchContext(scoped: true, isCancelled: isCancelled)), target)
        }
        if query.trimmingCharacters(in: .whitespaces).isEmpty { return [] }

        var items: [ResultItem] = []
        let context = SearchContext(scoped: false, isCancelled: isCancelled)
        for item in extensions where item.includeInRootSearch {
            items += tagged(item.results(for: query, context: context), item)
        }
        for target in extensions {
            if let entry = entry(for: target, query: query) { items.append(entry) }
        }
        items.sort { $0.score != $1.score ? $0.score > $1.score : $0.title < $1.title }
        if items.isEmpty {
            for fallback in fallbacks {
                items += tagged(fallback.results(for: query, context: SearchContext(scoped: true)), fallback)
            }
        }
        return Array(items.prefix(maxRootResults))
    }

    /// The root-search row that opens an extension, matched by keyword or name.
    private func entry(for target: LighthouseExtension, query: String) -> ResultItem? {
        let keyword = target.keyword ?? ""
        var candidates = [target.name]
        if !keyword.isEmpty { candidates.append(keyword) }
        guard let score = FuzzyMatcher.bestScore(query, candidates), score >= 500 else { return nil }
        let exactKeyword = !keyword.isEmpty && FuzzyMatcher.normalize(query) == FuzzyMatcher.normalize(keyword)
        let completion = keyword.isEmpty ? nil : keyword + " "
        var item = ResultItem(
            id: "entry:\(target.id)",
            title: target.name,
            subtitle: target.entrySubtitle,
            icon: target.icon,
            action: target.entryAction ?? .autocomplete(completion ?? ""),
            autocompletion: completion,
            // Below apps with the same text match, unless the keyword was typed exactly.
            score: exactKeyword ? 950 : score - 60
        )
        item.extensionID = target.id
        return item
    }

    private func tagged(_ items: [ResultItem], _ source: LighthouseExtension) -> [ResultItem] {
        items.map { item in
            var item = item
            item.extensionID = source.id
            return item
        }
    }
}
