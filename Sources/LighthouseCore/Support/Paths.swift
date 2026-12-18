import Foundation

public enum Paths {
    public static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// `~/Library/Application Support/Lighthouse`: clipboard history and usage counts. This is
    /// machine-local data; everything you configure lives in the config file instead.
    public static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Lighthouse", isDirectory: true)
    }

    public static func expandTilde(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }

    /// `/Users/me/Applications/Foo.app` → `~/Applications/Foo.app`.
    public static func abbreviate(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
