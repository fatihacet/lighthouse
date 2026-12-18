import Foundation

// The extension model borrows from both Alfred and Raycast:
// - Like an Alfred workflow's Script Filter, an extension turns a query into a list of items,
//   and each item carries the action to run when it is chosen (Alfred's `arg` + connected action).
// - Like a Raycast command, an extension has a keyword/name you can find from the root search,
//   and can be opened directly with its own hotkey ("scoped" mode, e.g. ⌘⇧V for the clipboard).
// Built-in extensions implement `LighthouseExtension` in Swift; user extensions are declared in
// the config (quicklinks, scripts) and wrapped by `QuicklinkExtension` and `ScriptExtension`.

/// What a result shows on the left.
public enum ResultIcon: Equatable, Sendable {
    case none
    /// The Finder icon of the file or app at this path.
    case file(String)
    /// The icon of the app with this bundle identifier.
    case app(bundleID: String)
    /// An image file.
    case image(String)
    /// An SF Symbol name.
    case symbol(String)
    /// Text drawn large, used for emoji.
    case text(String)
    /// A white SF Symbol on a colored rounded square (hex color), like the System Settings sidebar.
    case badge(symbol: String, color: String)

    /// Config icons: an SF Symbol name, or a path to an image file.
    public static func fromConfig(_ value: String?, fallback: ResultIcon) -> ResultIcon {
        guard let value, !value.isEmpty else { return fallback }
        if value.hasPrefix("/") || value.hasPrefix("~") { return .image(Paths.expandTilde(value)) }
        return .symbol(value)
    }
}

/// Text inserted at the caret of the frontmost app, without leaving it in the clipboard history.
public struct InsertRequest: Equatable, Sendable {
    public var text: String
    public var method: LighthouseConfig.InsertMethod
    /// Characters to move the caret left afterwards (a snippet's {cursor}).
    public var cursorOffset: Int

    public init(text: String, method: LighthouseConfig.InsertMethod, cursorOffset: Int = 0) {
        self.text = text
        self.method = method
        self.cursorOffset = cursorOffset
    }
}

/// What choosing a result does. The app carries these out; extensions only describe them.
public enum ResultAction {
    /// Opens an app, file or URL.
    case open(URL)
    /// Shows a file in Finder.
    case reveal(URL)
    /// Copies the text and pastes it into the frontmost app. It stays on the clipboard.
    case paste(String)
    /// Copies the text.
    case copy(String)
    /// Inserts the text into the frontmost app, leaving the clipboard as it was.
    case insert(InsertRequest)
    /// Replaces the search text and keeps the launcher open.
    case autocomplete(String)
    /// Shows a short message.
    case show(String)
    /// Closes the launcher, runs `work` in the background and then carries out the action it
    /// returns, if any (e.g. paste a script's output).
    case task(label: String, work: () -> ResultAction?)

    /// Shown in the launcher's footer, e.g. "↩ Paste".
    public var label: String {
        switch self {
        case let .open(url): return url.pathExtension == "app" ? "Open" : (url.isFileURL ? "Open" : "Open URL")
        case .reveal: return "Show in Finder"
        case .paste: return "Paste"
        case .copy: return "Copy"
        case .insert: return "Insert"
        case .autocomplete: return "Select"
        case .show: return "Show"
        case let .task(label, _): return label
        }
    }
}

public struct ResultItem {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var icon: ResultIcon
    /// ↩
    public var action: ResultAction
    /// ⌘↩
    public var alternateAction: ResultAction?
    /// ⇥ replaces the search text with this.
    public var autocompletion: String?
    /// Shown in a side panel (clipboard text, snippet expansion).
    public var preview: String?
    /// Higher ranks first in the root search.
    public var score: Int
    /// Set by the registry.
    public var extensionID = ""
    /// Called after the item's action ran (usage counts).
    public var onPerform: (() -> Void)?
    /// When set, ⌘⌫ deletes the item.
    public var onDelete: (() -> Void)?

    public init(
        id: String, title: String, subtitle: String? = nil, icon: ResultIcon = .none, action: ResultAction,
        alternateAction: ResultAction? = nil, autocompletion: String? = nil, preview: String? = nil,
        score: Int = 0, onPerform: (() -> Void)? = nil, onDelete: (() -> Void)? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.action = action
        self.alternateAction = alternateAction
        self.autocompletion = autocompletion
        self.preview = preview
        self.score = score
        self.onPerform = onPerform
        self.onDelete = onDelete
    }
}

public struct SearchContext {
    /// True when the extension owns the whole launcher: opened with its hotkey or keyword.
    public let scoped: Bool
    /// Becomes true when the user has typed on; long-running extensions should stop.
    public let isCancelled: () -> Bool

    public init(scoped: Bool, isCancelled: @escaping () -> Bool = { false }) {
        self.scoped = scoped
        self.isCancelled = isCancelled
    }
}

/// A source of results. `results(for:context:)` runs on a background queue, so implementations
/// must be thread-safe.
public protocol LighthouseExtension: AnyObject {
    /// Stable identifier, used for hotkey scopes and usage counts.
    var id: String { get }
    var name: String { get }
    /// Typing "<keyword> " scopes the launcher to this extension. nil: no keyword.
    var keyword: String? { get }
    var icon: ResultIcon { get }
    /// Whether results show up in the root search without a keyword (applications do).
    var includeInRootSearch: Bool { get }
    /// Search field placeholder while scoped to this extension.
    var placeholder: String { get }
    /// Help shown under the extension's entry in the root search.
    var entrySubtitle: String { get }
    /// What ↩ on the extension's root search entry does; nil autocompletes its keyword.
    var entryAction: ResultAction? { get }

    func results(for query: String, context: SearchContext) -> [ResultItem]
    /// Called when the launcher opens, e.g. to refresh an index.
    func prepare()
}

public extension LighthouseExtension {
    var keyword: String? { nil }
    var icon: ResultIcon { .symbol("puzzlepiece.extension") }
    var includeInRootSearch: Bool { false }
    var placeholder: String { "Search \(name)" }
    var entrySubtitle: String { keyword.map { "Type \"\($0) \" to search" } ?? "" }
    var entryAction: ResultAction? { nil }
    func prepare() {}
}
