import AppKit
import ApplicationServices
import Foundation
import LighthouseCore
import ServiceManagement

/// The system "Show Spotlight search" shortcut (⌘Space). While it is on, macOS takes ⌘Space
/// before any app can register it.
enum SpotlightShortcut {
    private static let domain = "com.apple.symbolichotkeys" as CFString
    private static let key = "AppleSymbolicHotKeys" as CFString
    /// Symbolic hotkey 64 with its default parameters: ASCII space, kVK_Space, ⌘.
    private static let id = "64"
    private static let defaultValue: [String: Any] = ["parameters": [32, 49, 1_048_576], "type": "standard"]

    private static func hotKeys() -> [String: Any] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? [String: Any] ?? [:]
    }

    static var isEnabled: Bool {
        guard let item = hotKeys()[id] as? [String: Any] else { return true }
        return (item["enabled"] as? Bool) ?? true
    }

    static func setEnabled(_ enabled: Bool) {
        var all = hotKeys()
        var item = all[id] as? [String: Any] ?? ["value": defaultValue]
        item["enabled"] = enabled
        // An entry without a key (parameters 65535) would come back enabled but unbound.
        let parameters = (item["value"] as? [String: Any])?["parameters"] as? [Int]
        if enabled, parameters?.first == 65535 { item["value"] = defaultValue }
        all[id] = item
        CFPreferencesSetValue(key, all as CFDictionary, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        // Applies the change without logging out.
        let tool = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
        guard FileManager.default.isExecutableFile(atPath: tool) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["-u"]
        try? process.run()
        process.waitUntilExit()
    }
}

enum LaunchAtLogin {
    static func apply(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled, service.status != .enabled {
                try service.register()
            } else if !enabled, service.status == .enabled {
                try service.unregister()
            }
        } catch {
            NSLog("Lighthouse: launch at login \(enabled ? "register" : "unregister") failed: \(error)")
        }
    }
}

/// Pasting into other apps and watching keystrokes for snippets both need Accessibility access.
enum Accessibility {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that leads to System Settings, if access is missing.
    static func requestIfNeeded() {
        guard !isTrusted else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}

/// Small persistent state that is not configuration (what Lighthouse changed on this Mac).
struct AppState: Codable {
    /// Set when Lighthouse turned the Spotlight shortcut off, so it can turn it back on.
    var disabledSpotlightShortcut = false

    private static var url: URL { Paths.supportDirectory.appendingPathComponent("state.json") }

    static func load() -> AppState {
        guard let data = try? Data(contentsOf: url), let state = try? JSONDecoder().decode(AppState.self, from: data)
        else { return AppState() }
        return state
    }

    func save() {
        try? FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: Self.url, options: .atomic) }
    }
}
