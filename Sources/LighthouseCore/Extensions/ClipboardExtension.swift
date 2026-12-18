import Foundation

/// Clipboard history: ↩ pastes into the app you were in, ⌘↩ copies, ⌘⌫ deletes.
public final class ClipboardExtension: LighthouseExtension {
    public let id = "clipboard"
    public let name = "Clipboard History"
    public let keyword: String?
    public var icon: ResultIcon { .symbol("doc.on.clipboard") }
    public var placeholder: String { "Search clipboard history" }

    private let store: ClipboardStore

    public init(config: LighthouseConfig.Clipboard, store: ClipboardStore) {
        self.keyword = config.keyword.isEmpty ? nil : config.keyword
        self.store = store
    }

    public func results(for query: String, context: SearchContext) -> [ResultItem] {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        let now = Date()
        return store.items(matching: query, limit: 500).map { entry in
            let lines = entry.text.trimmingCharacters(in: .newlines).components(separatedBy: .newlines).count
            var details = [formatter.localizedString(for: entry.date, relativeTo: now)]
            if let source = entry.sourceName { details.insert(source, at: 0) }
            details.append(lines > 1 ? "\(lines) lines" : "\(entry.text.count) characters")
            return ResultItem(
                id: "clipboard:\(entry.id)",
                title: TextFormatting.singleLine(entry.text, limit: 200),
                subtitle: details.joined(separator: " · "),
                icon: entry.sourceBundleID.map { .app(bundleID: $0) } ?? .symbol("doc.plaintext"),
                action: .paste(entry.text),
                alternateAction: .copy(entry.text),
                preview: String(entry.text.prefix(20_000)),
                onDelete: { [store] in store.delete(id: entry.id) }
            )
        }
    }
}

public enum TextFormatting {
    /// Collapses whitespace runs (including newlines) to single spaces and truncates.
    public static func singleLine(_ text: String, limit: Int) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return collapsed.count > limit ? String(collapsed.prefix(limit)) + "…" : collapsed
    }
}
