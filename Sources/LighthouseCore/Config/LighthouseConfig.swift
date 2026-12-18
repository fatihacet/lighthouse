import Foundation

/// Everything Lighthouse does is driven by this file (`~/.config/lighthouse/config.json`).
/// Every key is optional: a missing key falls back to the default below, so a config written
/// for an older version keeps working and `{}` is a valid config.
public struct LighthouseConfig: Equatable, Decodable {
    public var hotkeys = Hotkeys()
    /// Turns off the system ⌘Space Spotlight shortcut so the launcher can take it over.
    public var replaceSpotlightShortcut = true
    public var launchAtLogin = true
    public var launcher = Launcher()
    public var applications = Applications()
    public var clipboard = Clipboard()
    public var snippets = Snippets()
    public var emoji = Emoji()
    public var systemSettings = SystemSettings()
    public var quicklinks: [Quicklink] = [
        Quicklink(id: "google", keyword: "g", title: "Google", url: "https://www.google.com/search?q={query}"),
        Quicklink(id: "github", keyword: "gh", title: "GitHub", url: "https://github.com/search?q={query}"),
    ]
    public var scripts: [ScriptCommand] = [
        ScriptCommand(
            id: "uuid", keyword: "uuid", title: "New UUID", command: "uuidgen | tr -d '\\n'",
            mode: .run, output: .paste
        ),
    ]

    public init() {}

    enum CodingKeys: String, CodingKey {
        case hotkeys, replaceSpotlightShortcut, launchAtLogin, launcher, applications, clipboard, snippets, emoji,
             systemSettings, quicklinks, scripts
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hotkeys = try c.value(.hotkeys, default: hotkeys)
        replaceSpotlightShortcut = try c.value(.replaceSpotlightShortcut, default: replaceSpotlightShortcut)
        launchAtLogin = try c.value(.launchAtLogin, default: launchAtLogin)
        launcher = try c.value(.launcher, default: launcher)
        applications = try c.value(.applications, default: applications)
        clipboard = try c.value(.clipboard, default: clipboard)
        snippets = try c.value(.snippets, default: snippets)
        emoji = try c.value(.emoji, default: emoji)
        systemSettings = try c.value(.systemSettings, default: systemSettings)
        quicklinks = try c.value(.quicklinks, default: quicklinks)
        scripts = try c.value(.scripts, default: scripts)
    }

    /// Global shortcuts, e.g. "cmd+space" or "ctrl+alt+e". An empty string disables one.
    public struct Hotkeys: Equatable, Decodable {
        public var launcher = "cmd+space"
        public var clipboard = "cmd+shift+v"
        public var emoji = "ctrl+cmd+space"
        public var snippets = ""

        public init() {}
        enum CodingKeys: String, CodingKey { case launcher, clipboard, emoji, snippets }
        public init(from decoder: Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            launcher = try c.value(.launcher, default: launcher)
            clipboard = try c.value(.clipboard, default: clipboard)
            emoji = try c.value(.emoji, default: emoji)
            snippets = try c.value(.snippets, default: snippets)
        }
    }

    public struct Launcher: Equatable, Decodable {
        public var width = 720.0
        public var maxVisibleResults = 8
        /// Quicklink ids offered when nothing matches, like Alfred's fallback searches.
        public var fallbacks = ["google"]

        public init() {}
        enum CodingKeys: String, CodingKey { case width, maxVisibleResults, fallbacks }
        public init(from decoder: Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            width = try c.value(.width, default: width)
            maxVisibleResults = try c.value(.maxVisibleResults, default: maxVisibleResults)
            fallbacks = try c.value(.fallbacks, default: fallbacks)
        }
    }

    public struct Applications: Equatable, Decodable {
        /// Folders scanned two levels deep for .app bundles, or individual .app paths.
        public var searchPaths = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/System/Library/CoreServices/Applications",
            "/System/Library/CoreServices/Finder.app",
            "~/Applications",
        ]
        /// App names or bundle identifiers to hide.
        public var exclude: [String] = []

        public init() {}
        enum CodingKeys: String, CodingKey { case searchPaths, exclude }
        public init(from decoder: Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            searchPaths = try c.value(.searchPaths, default: searchPaths)
            exclude = try c.value(.exclude, default: exclude)
        }
    }

    public struct Clipboard: Equatable, Decodable {
        public var enabled = true
        public var keyword = "clip"
        public var retentionDays = 90
        /// Longer copies (in characters) are not recorded.
        public var maxItemLength = 200_000
        /// Copies made while one of these apps is frontmost are never recorded. A trailing `*`
        /// matches a prefix, e.g. "com.1password.*".
        public var ignoredApps = [
            "com.1password.*",
            "com.agilebits.onepassword*",
            "com.bitwarden.desktop",
            "com.apple.Passwords",
            "com.apple.keychainaccess",
        ]

        public init() {}
        enum CodingKeys: String, CodingKey { case enabled, keyword, retentionDays, maxItemLength, ignoredApps }
        public init(from decoder: Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.value(.enabled, default: enabled)
            keyword = try c.value(.keyword, default: keyword)
            retentionDays = try c.value(.retentionDays, default: retentionDays)
            maxItemLength = try c.value(.maxItemLength, default: maxItemLength)
            ignoredApps = try c.value(.ignoredApps, default: ignoredApps)
        }
    }

    public enum InsertMethod: String, Equatable, Decodable, Sendable {
        /// Puts the text on the clipboard, presses ⌘V and restores the previous clipboard.
        case paste
        /// Types the text as keystrokes. Leaves the clipboard alone; slower for long text.
        case type
    }

    public struct Snippets: Equatable, Decodable {
        public var enabled = true
        public var keyword = "snip"
        public var insertMethod = InsertMethod.paste
        /// Bundle identifiers of apps where typing a trigger never expands it.
        public var excludedApps: [String] = []
        public var items = [
            Snippet(trigger: ";date", expansion: "{date:yyyy-MM-dd}", name: "Today's date"),
            Snippet(trigger: ";now", expansion: "{date:yyyy-MM-dd HH:mm}", name: "Date and time"),
            Snippet(trigger: ";shrug", expansion: "¯\\_(ツ)_/¯", name: "Shrug"),
        ]

        public init() {}
        enum CodingKeys: String, CodingKey { case enabled, keyword, insertMethod, excludedApps, items }
        public init(from decoder: Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.value(.enabled, default: enabled)
            keyword = try c.value(.keyword, default: keyword)
            insertMethod = try c.value(.insertMethod, default: insertMethod)
            excludedApps = try c.value(.excludedApps, default: excludedApps)
            items = try c.value(.items, default: items)
        }
    }

    /// Typing `trigger` anywhere replaces it with `expansion`. Placeholders: {date}, {time},
    /// {datetime}, {date:<format>}, {clipboard}, {cursor}.
    public struct Snippet: Equatable, Decodable {
        public var trigger: String
        public var expansion: String
        public var name: String?

        public init(trigger: String, expansion: String, name: String? = nil) {
            self.trigger = trigger
            self.expansion = expansion
            self.name = name
        }
    }

    public struct Emoji: Equatable, Decodable {
        public var enabled = true
        public var keyword = "emoji"
        public var insertMethod = InsertMethod.type

        public init() {}
        enum CodingKeys: String, CodingKey { case enabled, keyword, insertMethod }
        public init(from decoder: Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.value(.enabled, default: enabled)
            keyword = try c.value(.keyword, default: keyword)
            insertMethod = try c.value(.insertMethod, default: insertMethod)
        }
    }

    /// System Settings panes ("Privacy & Security", "Wi-Fi") in the root search.
    public struct SystemSettings: Equatable, Decodable {
        public var enabled = true
        public var keyword = "settings"

        public init() {}
        enum CodingKeys: String, CodingKey { case enabled, keyword }
        public init(from decoder: Decoder) throws {
            self.init()
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.value(.enabled, default: enabled)
            keyword = try c.value(.keyword, default: keyword)
        }
    }

    /// Opens a URL built from the query: "g swift" opens a Google search for "swift".
    public struct Quicklink: Equatable, Decodable {
        public var id: String
        public var keyword: String
        public var title: String
        /// `{query}` is replaced by the percent-encoded query.
        public var url: String
        /// An SF Symbol name or an image path.
        public var icon: String?

        public init(id: String, keyword: String, title: String, url: String, icon: String? = nil) {
            self.id = id
            self.keyword = keyword
            self.title = title
            self.url = url
            self.icon = icon
        }

        enum CodingKeys: String, CodingKey { case id, keyword, title, url, icon }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            keyword = try c.decode(String.self, forKey: .keyword)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? keyword
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? keyword
            url = try c.decode(String.self, forKey: .url)
            icon = try c.decodeIfPresent(String.self, forKey: .icon)
        }
    }

    /// A shell command behind a keyword. `list` commands print results (Alfred Script Filter JSON
    /// or one result per line) for each query; `run` commands run once when chosen.
    public struct ScriptCommand: Equatable, Decodable {
        public enum Mode: String, Equatable, Decodable { case list, run }
        public enum Action: String, Equatable, Decodable { case open, copy, paste, type, run }
        public enum Output: String, Equatable, Decodable { case none, copy, paste, type, show }

        public var id: String
        public var keyword: String
        public var title: String
        public var subtitle: String?
        /// Run with /bin/zsh. The query is `$1` and `$LH_QUERY`; the working directory is the
        /// config folder, so relative script paths work.
        public var command: String
        public var mode = Mode.list
        /// list mode: what choosing a result does with its `arg`.
        public var action = Action.open
        /// list mode with action "run": the command that receives the chosen `arg` as `$1`.
        public var runCommand: String?
        /// run mode, and list mode with action "run": what to do with the command's output.
        public var output = Output.none
        public var icon: String?
        public var timeout = 10.0

        public init(
            id: String, keyword: String, title: String, subtitle: String? = nil, command: String,
            mode: Mode = .list, action: Action = .open, runCommand: String? = nil, output: Output = .none,
            icon: String? = nil, timeout: Double = 10
        ) {
            self.id = id
            self.keyword = keyword
            self.title = title
            self.subtitle = subtitle
            self.command = command
            self.mode = mode
            self.action = action
            self.runCommand = runCommand
            self.output = output
            self.icon = icon
            self.timeout = timeout
        }

        enum CodingKeys: String, CodingKey {
            case id, keyword, title, subtitle, command, mode, action, runCommand, output, icon, timeout
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            keyword = try c.decode(String.self, forKey: .keyword)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? keyword
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? keyword
            subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
            command = try c.decode(String.self, forKey: .command)
            mode = try c.value(.mode, default: .list)
            action = try c.value(.action, default: .open)
            runCommand = try c.decodeIfPresent(String.self, forKey: .runCommand)
            output = try c.value(.output, default: .none)
            icon = try c.decodeIfPresent(String.self, forKey: .icon)
            timeout = try c.value(.timeout, default: 10)
        }
    }
}

extension KeyedDecodingContainer {
    /// Decodes an optional key, falling back to `defaultValue`. A present key of the wrong type
    /// still throws, so typos in values are reported instead of silently ignored.
    func value<T: Decodable>(_ key: Key, default defaultValue: @autoclosure () -> T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? defaultValue()
    }
}
