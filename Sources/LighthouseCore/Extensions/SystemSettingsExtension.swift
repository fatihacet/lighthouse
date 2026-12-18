import Foundation

/// Finds System Settings panes ("Privacy & Security", "Wi-Fi", ...) from the root search and opens
/// them directly, like Spotlight and Alfred's System Preferences results.
///
/// macOS has no public list of panes with their sidebar titles: each pane is a Settings extension
/// (`com.apple.Settings.extension.ui`) whose bundle names don't match what the sidebar shows. So the
/// panes are listed here by hand with their sidebar titles, and only the ones whose extension is
/// installed on this Mac are offered (e.g. Battery only on laptops, Touch ID only with a sensor).
public final class SystemSettingsExtension: LighthouseExtension {
    public struct Pane: Equatable, Sendable {
        public var title: String
        /// The Settings extension's bundle identifier; also the deep link target.
        public var extensionID: String
        /// A section inside the pane, e.g. "Privacy_Accessibility".
        public var anchor: String?
        /// Shown in the subtitle: "System Settings › <parent>".
        public var parent: String?
        public var symbol: String
        /// Hex color of the icon's rounded square, as in the Settings sidebar.
        public var color: String
        public var keywords: [String]

        public init(
            _ title: String, _ extensionID: String, anchor: String? = nil, parent: String? = nil,
            symbol: String, color: String, keywords: [String] = []
        ) {
            self.title = title
            self.extensionID = extensionID
            self.anchor = anchor
            self.parent = parent
            self.symbol = symbol
            self.color = color
            self.keywords = keywords
        }

        public var url: URL {
            var string = "x-apple.systempreferences:\(extensionID)"
            if let anchor { string += "?\(anchor)" }
            return URL(string: string)!
        }

        public var key: String { "settings:\(extensionID)\(anchor.map { "?\($0)" } ?? "")" }
    }

    public let id = "settings"
    public let name = "System Settings"
    public let keyword: String?
    public let icon: ResultIcon = .app(bundleID: "com.apple.systempreferences")
    public let includeInRootSearch = true
    public let placeholder = "Search System Settings"
    public var entrySubtitle: String { keyword.map { "Type \"\($0) \" to list all panes" } ?? "" }

    public let panes: [Pane]
    private let usage: UsageStore

    /// `installed`: the Settings extension identifiers on this Mac; nil scans the system.
    public init(usage: UsageStore, keyword: String? = "settings", installed: Set<String>? = nil) {
        self.usage = usage
        self.keyword = keyword?.isEmpty == true ? nil : keyword
        let available = installed ?? Self.installedExtensionIDs()
        // If the scan found nothing (a future macOS moved them), show everything rather than nothing.
        panes = available.isEmpty ? Self.allPanes : Self.allPanes.filter { available.contains($0.extensionID) }
    }

    public func results(for query: String, context: SearchContext) -> [ResultItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return panes.compactMap { pane -> ResultItem? in
            let score: Int
            if trimmed.isEmpty {
                guard context.scoped else { return nil }
                score = usage.boost(pane.key)
            } else {
                // Titles rank like apps; keywords ("wifi", "dark mode") match a little lower.
                let titleScore = FuzzyMatcher.bestScore(trimmed, [pane.title]) ?? 0
                let keywordScore = (FuzzyMatcher.bestScore(trimmed, pane.keywords) ?? 0) - 100
                let match = max(titleScore, keywordScore)
                guard match >= (context.scoped ? 300 : 500) else { return nil }
                // Just below an app with the same match, so "safari" still puts Safari first.
                score = match - 5 + usage.boost(pane.key)
            }
            let key = pane.key
            return ResultItem(
                id: key,
                title: pane.title,
                subtitle: ["System Settings", pane.parent].compactMap { $0 }.joined(separator: " › "),
                icon: .badge(symbol: pane.symbol, color: pane.color),
                action: .open(pane.url),
                score: score,
                onPerform: { [usage] in usage.record(key) }
            )
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title < $1.title }
    }

    /// Bundle identifiers of the Settings extensions installed on this Mac.
    public static func installedExtensionIDs() -> Set<String> {
        let folders = [
            "/System/Library/ExtensionKit/Extensions",
            "/System/Cryptexes/App/System/Library/CoreServices",
            "/System/Library/CoreServices/Spotlight.app/Contents/Extensions",
        ]
        var ids = Set<String>()
        for folder in folders {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for name in names where name.hasSuffix(".appex") {
                let plist = URL(fileURLWithPath: folder).appendingPathComponent(name).appendingPathComponent("Contents/Info.plist")
                guard let info = NSDictionary(contentsOf: plist),
                      let attributes = info["EXAppExtensionAttributes"] as? [String: Any],
                      attributes["EXExtensionPointIdentifier"] as? String == "com.apple.Settings.extension.ui",
                      let id = info["CFBundleIdentifier"] as? String
                else { continue }
                ids.insert(id)
            }
        }
        return ids
    }

    // Colors follow the Settings sidebar.
    private static let blue = "#0A84FF", gray = "#8E8E93", green = "#30D158", red = "#FF453A"
    private static let orange = "#FF9F0A", purple = "#BF5AF2", indigo = "#5E5CE6", teal = "#40C8E0"
    private static let pink = "#FF375F", black = "#1C1C1E", yellow = "#FFD60A"

    private static let privacy = "com.apple.settings.PrivacySecurity.extension"

    public static let allPanes: [Pane] = [
        Pane("Apple Account", "com.apple.systempreferences.AppleIDSettings", symbol: "person.crop.circle.fill", color: blue, keywords: ["apple id", "icloud", "account"]),
        Pane("Family", "com.apple.Family-Settings.extension", symbol: "person.3.fill", color: blue, keywords: ["family sharing"]),
        Pane("Wi-Fi", "com.apple.wifi-settings-extension", symbol: "wifi", color: blue, keywords: ["wifi", "wireless", "network"]),
        Pane("Bluetooth", "com.apple.BluetoothSettings", symbol: "dot.radiowaves.left.and.right", color: blue, keywords: ["airpods", "devices"]),
        Pane("Network", "com.apple.Network-Settings.extension", symbol: "network", color: blue, keywords: ["ethernet", "firewall", "proxy", "dns"]),
        Pane("VPN", "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension", symbol: "network.badge.shield.half.filled", color: blue),
        Pane("Battery", "com.apple.Battery-Settings.extension", symbol: "battery.100percent", color: green, keywords: ["power", "energy", "low power mode"]),
        Pane("General", "com.apple.systempreferences.GeneralSettings", symbol: "gearshape.fill", color: gray),
        Pane("About", "com.apple.SystemProfiler.AboutExtension", parent: "General", symbol: "info.circle.fill", color: gray, keywords: ["about this mac", "serial number", "macos version"]),
        Pane("Software Update", "com.apple.Software-Update-Settings.extension", parent: "General", symbol: "arrow.triangle.2.circlepath", color: gray, keywords: ["update", "upgrade"]),
        Pane("Storage", "com.apple.settings.Storage", parent: "General", symbol: "internaldrive.fill", color: gray, keywords: ["disk", "space"]),
        Pane("AirDrop & Handoff", "com.apple.AirDrop-Handoff-Settings.extension", parent: "General", symbol: "airplayaudio", color: gray, keywords: ["airdrop", "handoff", "airplay receiver"]),
        Pane("Login Items & Extensions", "com.apple.LoginItems-Settings.extension", parent: "General", symbol: "list.bullet.rectangle.fill", color: gray, keywords: ["login items", "startup", "background items", "extensions"]),
        Pane("Language & Region", "com.apple.Localization-Settings.extension", parent: "General", symbol: "globe", color: gray, keywords: ["language", "region", "locale", "format"]),
        Pane("Date & Time", "com.apple.Date-Time-Settings.extension", parent: "General", symbol: "clock.fill", color: gray, keywords: ["date", "time", "clock", "timezone"]),
        Pane("Sharing", "com.apple.Sharing-Settings.extension", parent: "General", symbol: "figure.walk.diamond.fill", color: gray, keywords: ["file sharing", "screen sharing", "remote login", "ssh", "computer name", "hostname"]),
        Pane("Time Machine", "com.apple.Time-Machine-Settings.extension", parent: "General", symbol: "clock.arrow.circlepath", color: gray, keywords: ["backup"]),
        Pane("Transfer or Reset", "com.apple.Transfer-Reset-Settings.extension", parent: "General", symbol: "arrow.counterclockwise", color: gray, keywords: ["erase", "reset", "migration"]),
        Pane("Startup Disk", "com.apple.Startup-Disk-Settings.extension", parent: "General", symbol: "internaldrive", color: gray, keywords: ["boot"]),
        Pane("Device Management", "com.apple.Profiles-Settings.extension", parent: "General", symbol: "checkmark.shield.fill", color: gray, keywords: ["profiles", "mdm"]),
        Pane("Accessibility", "com.apple.Accessibility-Settings.extension", symbol: "accessibility", color: blue, keywords: ["zoom", "voiceover", "reduce motion"]),
        Pane("Appearance", "com.apple.Appearance-Settings.extension", symbol: "circle.lefthalf.filled", color: black, keywords: ["dark mode", "light mode", "accent color", "theme"]),
        Pane("Menu Bar", "com.apple.ControlCenter-Settings.extension", symbol: "menubar.rectangle", color: gray, keywords: ["control center", "menu bar"]),
        Pane("Siri", "com.apple.Siri-Settings.extension", symbol: "mic.fill", color: purple, keywords: ["apple intelligence", "siri"]),
        Pane("Spotlight", "com.apple.Spotlight-Settings.extension", symbol: "magnifyingglass", color: gray, keywords: ["search"]),
        Pane("Desktop & Dock", "com.apple.Desktop-Settings.extension", symbol: "dock.rectangle", color: black, keywords: ["dock", "stage manager", "mission control", "hot corners", "windows"]),
        Pane("Displays", "com.apple.Displays-Settings.extension", symbol: "sun.max.fill", color: blue, keywords: ["monitor", "resolution", "brightness", "night shift"]),
        Pane("Wallpaper", "com.apple.Wallpaper-Settings.extension", symbol: "photo.fill", color: teal, keywords: ["background", "screen saver"]),
        Pane("Notifications", "com.apple.Notifications-Settings.extension", symbol: "bell.badge.fill", color: red),
        Pane("Sound", "com.apple.Sound-Settings.extension", symbol: "speaker.wave.3.fill", color: pink, keywords: ["volume", "audio", "output", "input", "microphone"]),
        Pane("Focus", "com.apple.Focus-Settings.extension", symbol: "moon.fill", color: indigo, keywords: ["do not disturb", "dnd"]),
        Pane("Screen Time", "com.apple.Screen-Time-Settings.extension", symbol: "hourglass", color: indigo),
        Pane("Lock Screen", "com.apple.Lock-Screen-Settings.extension", symbol: "lock.fill", color: black, keywords: ["screen saver", "sleep"]),
        Pane("Privacy & Security", privacy, symbol: "hand.raised.fill", color: blue, keywords: ["privacy", "security", "permissions", "filevault", "gatekeeper"]),
        Pane("Accessibility Permissions", privacy, anchor: "Privacy_Accessibility", parent: "Privacy & Security", symbol: "accessibility", color: blue, keywords: ["accessibility access", "permissions"]),
        Pane("Full Disk Access", privacy, anchor: "Privacy_AllFiles", parent: "Privacy & Security", symbol: "folder.fill", color: blue, keywords: ["permissions"]),
        Pane("Screen & System Audio Recording", privacy, anchor: "Privacy_ScreenCapture", parent: "Privacy & Security", symbol: "record.circle", color: red, keywords: ["screen recording", "permissions"]),
        Pane("Input Monitoring", privacy, anchor: "Privacy_ListenEvent", parent: "Privacy & Security", symbol: "keyboard.fill", color: gray, keywords: ["permissions"]),
        Pane("Microphone", privacy, anchor: "Privacy_Microphone", parent: "Privacy & Security", symbol: "mic.fill", color: orange, keywords: ["permissions"]),
        Pane("Camera", privacy, anchor: "Privacy_Camera", parent: "Privacy & Security", symbol: "camera.fill", color: gray, keywords: ["webcam", "permissions"]),
        Pane("Location Services", privacy, anchor: "Privacy_LocationServices", parent: "Privacy & Security", symbol: "location.fill", color: blue, keywords: ["permissions"]),
        Pane("Automation", privacy, anchor: "Privacy_Automation", parent: "Privacy & Security", symbol: "gearshape.2.fill", color: gray, keywords: ["apple events", "permissions"]),
        Pane("Touch ID & Password", "com.apple.Touch-ID-Settings.extension", symbol: "touchid", color: pink, keywords: ["fingerprint", "password"]),
        Pane("Users & Groups", "com.apple.Users-Groups-Settings.extension", symbol: "person.2.fill", color: blue, keywords: ["users", "accounts", "guest"]),
        Pane("Internet Accounts", "com.apple.Internet-Accounts-Settings.extension", symbol: "at", color: blue, keywords: ["mail accounts", "google account"]),
        Pane("Passwords", "com.apple.Passwords-Settings.extension", symbol: "key.fill", color: gray),
        Pane("Game Center", "com.apple.Game-Center-Settings.extension", symbol: "gamecontroller.fill", color: pink),
        Pane("Game Controllers", "com.apple.Game-Controller-Settings.extension", symbol: "gamecontroller", color: gray),
        Pane("Wallet & Apple Pay", "com.apple.WalletSettingsExtension", symbol: "wallet.pass.fill", color: black, keywords: ["apple pay", "cards"]),
        Pane("Keyboard", "com.apple.Keyboard-Settings.extension", symbol: "keyboard", color: gray, keywords: ["shortcuts", "input sources", "dictation", "key repeat"]),
        Pane("Mouse", "com.apple.Mouse-Settings.extension", symbol: "computermouse.fill", color: gray, keywords: ["scroll", "tracking speed"]),
        Pane("Trackpad", "com.apple.Trackpad-Settings.extension", symbol: "rectangle.and.hand.point.up.left.fill", color: gray, keywords: ["tap to click", "gestures", "scroll"]),
        Pane("Printers & Scanners", "com.apple.Print-Scan-Settings.extension", symbol: "printer.fill", color: gray, keywords: ["printer", "scanner"]),
        Pane("Headphones", "com.apple.HeadphoneSettings", symbol: "headphones", color: gray, keywords: ["airpods"]),
    ]
}
