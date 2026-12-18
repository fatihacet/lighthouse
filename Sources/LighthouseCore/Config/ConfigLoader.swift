import Foundation

public enum ConfigLoader {
    /// Written on first launch. It spells out every default so the file documents itself;
    /// `ConfigTests` checks that it decodes to exactly `LighthouseConfig()`.
    public static let defaultJSON = #"""
    {
      "hotkeys": {
        "launcher": "cmd+space",
        "clipboard": "cmd+shift+v",
        "emoji": "ctrl+cmd+space",
        "snippets": ""
      },
      "replaceSpotlightShortcut": true,
      "launchAtLogin": true,
      "launcher": {
        "width": 720,
        "maxVisibleResults": 8,
        "fallbacks": ["google"]
      },
      "applications": {
        "searchPaths": [
          "/Applications",
          "/System/Applications",
          "/System/Applications/Utilities",
          "/System/Library/CoreServices/Applications",
          "/System/Library/CoreServices/Finder.app",
          "~/Applications"
        ],
        "exclude": []
      },
      "clipboard": {
        "enabled": true,
        "keyword": "clip",
        "retentionDays": 90,
        "maxItemLength": 200000,
        "ignoredApps": [
          "com.1password.*",
          "com.agilebits.onepassword*",
          "com.bitwarden.desktop",
          "com.apple.Passwords",
          "com.apple.keychainaccess"
        ]
      },
      "snippets": {
        "enabled": true,
        "keyword": "snip",
        "insertMethod": "paste",
        "excludedApps": [],
        "items": [
          { "trigger": ";date", "expansion": "{date:yyyy-MM-dd}", "name": "Today's date" },
          { "trigger": ";now", "expansion": "{date:yyyy-MM-dd HH:mm}", "name": "Date and time" },
          { "trigger": ";shrug", "expansion": "¯\\_(ツ)_/¯", "name": "Shrug" }
        ]
      },
      "emoji": {
        "enabled": true,
        "keyword": "emoji",
        "insertMethod": "type"
      },
      "systemSettings": {
        "enabled": true,
        "keyword": "settings"
      },
      "quicklinks": [
        { "id": "google", "keyword": "g", "title": "Google", "url": "https://www.google.com/search?q={query}" },
        { "id": "github", "keyword": "gh", "title": "GitHub", "url": "https://github.com/search?q={query}" }
      ],
      "scripts": [
        { "id": "uuid", "keyword": "uuid", "title": "New UUID", "command": "uuidgen | tr -d '\\n'", "mode": "run", "output": "paste" }
      ]
    }

    """#

    /// `$LIGHTHOUSE_CONFIG`, or `~/.config/lighthouse/config.json`.
    public static var defaultURL: URL {
        if let override = ProcessInfo.processInfo.environment["LIGHTHOUSE_CONFIG"], !override.isEmpty {
            return URL(fileURLWithPath: Paths.expandTilde(override))
        }
        return Paths.home.appendingPathComponent(".config/lighthouse/config.json")
    }

    /// Reads the config, writing the default one first if the file does not exist.
    public static func load(from url: URL = defaultURL) throws -> LighthouseConfig {
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(defaultJSON.utf8).write(to: url, options: .atomic)
        }
        return try decode(Data(contentsOf: url))
    }

    /// Decodes a config. JSON5 is accepted, so comments and trailing commas are fine.
    public static func decode(_ data: Data) throws -> LighthouseConfig {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        return try decoder.decode(LighthouseConfig.self, from: data)
    }

    /// A one-line explanation of a load failure, naming the offending key path.
    public static func describe(_ error: Error) -> String {
        func path(_ codingPath: [CodingKey]) -> String {
            let parts = codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
            return parts.isEmpty ? "(root)" : parts.joined(separator: ".").replacingOccurrences(of: ".[", with: "[")
        }
        guard let error = error as? DecodingError else { return error.localizedDescription }
        switch error {
        case let .typeMismatch(type, context):
            return "\(path(context.codingPath)): expected \(type)"
        case let .valueNotFound(type, context):
            return "\(path(context.codingPath)): missing \(type)"
        case let .keyNotFound(key, context):
            return "\(path(context.codingPath + [key])): required key is missing"
        case let .dataCorrupted(context):
            let underlying = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            if context.codingPath.isEmpty { return "Invalid JSON: \(underlying ?? context.debugDescription)" }
            return "\(path(context.codingPath)): \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}
