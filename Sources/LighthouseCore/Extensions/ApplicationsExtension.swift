import Foundation

/// Finds and opens apps. This is the only extension in the root search by default.
public final class ApplicationsExtension: LighthouseExtension {
    public struct App: Equatable {
        public let path: String
        /// Where `path` really points; its Finder icon has no alias badge.
        public let resolvedPath: String
        /// Localized name as Finder shows it.
        public let displayName: String
        public let bundleID: String?
        /// Display name, file name and bundle name, so both "Sistem Ayarları" and "System Settings" match.
        public let names: [String]
    }

    public let id = "applications"
    public let name = "Applications"
    public var icon: ResultIcon { .symbol("square.grid.3x3") }
    public var includeInRootSearch: Bool { true }

    private let config: LighthouseConfig.Applications
    private let usage: UsageStore
    private let lock = NSLock()
    private var apps: [App] = []
    private var lastScan: Date?
    private var scanning = false

    public init(config: LighthouseConfig.Applications, usage: UsageStore, scanNow: Bool = true) {
        self.config = config
        self.usage = usage
        if scanNow { rescanInBackground() }
    }

    /// Rescans when the launcher opens, at most every 30 seconds, so new apps show up.
    public func prepare() {
        lock.lock()
        let stale = lastScan.map { Date().timeIntervalSince($0) > 30 } ?? true
        lock.unlock()
        if stale { rescanInBackground() }
    }

    public var allApps: [App] {
        lock.lock()
        defer { lock.unlock() }
        return apps
    }

    public func rescanInBackground() {
        lock.lock()
        guard !scanning else { lock.unlock(); return }
        scanning = true
        lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let found = Self.scan(paths: config.searchPaths, exclude: config.exclude)
            lock.lock()
            apps = found
            lastScan = Date()
            scanning = false
            lock.unlock()
        }
    }

    /// Synchronous scan, for tests and the first search.
    public func rescanNow() {
        let found = Self.scan(paths: config.searchPaths, exclude: config.exclude)
        lock.lock()
        apps = found
        lastScan = Date()
        lock.unlock()
    }

    public func results(for query: String, context: SearchContext) -> [ResultItem] {
        var snapshot = allApps
        if snapshot.isEmpty {
            rescanNow()
            snapshot = allApps
        }
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return snapshot.compactMap { app -> ResultItem? in
            let key = "app:\(app.path)"
            let score: Int
            if trimmed.isEmpty {
                // Scoped with no query ("apps "): list everything, most used first.
                score = usage.boost(key)
            } else {
                guard let match = FuzzyMatcher.bestScore(trimmed, app.names), match >= 300 else { return nil }
                score = match + usage.boost(key)
            }
            let url = URL(fileURLWithPath: app.path)
            return ResultItem(
                id: key,
                title: app.displayName,
                subtitle: Paths.abbreviate(app.path),
                icon: .file(app.resolvedPath),
                action: .open(url),
                alternateAction: .reveal(url),
                score: score,
                onPerform: { [usage] in usage.record(key) }
            )
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title < $1.title }
    }

    static func scan(paths: [String], exclude: [String]) -> [App] {
        var result: [App] = []
        var seenPaths = Set<String>()
        var seenBundleIDs = Set<String>()
        let excluded = Set(exclude.map { $0.lowercased() })

        func add(_ url: URL) {
            // Dedupe on the real location but show and open the path as listed
            // (/Applications/Safari.app rather than the cryptex it links to).
            let path = url.path
            let resolvedPath = url.resolvingSymlinksInPath().path
            guard seenPaths.insert(resolvedPath).inserted else { return }
            let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
            let bundleID = info?["CFBundleIdentifier"] as? String
            if let bundleID, !seenBundleIDs.insert(bundleID).inserted { return }
            let fileName = url.deletingPathExtension().lastPathComponent
            var displayName = FileManager.default.displayName(atPath: url.path)
            if displayName.hasSuffix(".app") { displayName = String(displayName.dropLast(4)) }
            var names = [displayName, fileName]
            if let bundleName = info?["CFBundleName"] as? String { names.append(bundleName) }
            if let bundleDisplayName = info?["CFBundleDisplayName"] as? String { names.append(bundleDisplayName) }
            names = Array(NSOrderedSet(array: names)) as? [String] ?? names
            let hidden = names.contains { excluded.contains($0.lowercased()) }
                || bundleID.map { excluded.contains($0.lowercased()) } == true
            guard !hidden else { return }
            result.append(App(path: path, resolvedPath: resolvedPath, displayName: displayName, bundleID: bundleID, names: names))
        }

        func walk(_ url: URL, depth: Int) {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey]
            ) else { return }
            // Not .skipsHiddenFiles: /Applications/Safari.app is a symlink into the Safari cryptex
            // that macOS flags as hidden.
            for item in contents where !item.lastPathComponent.hasPrefix(".") {
                if item.pathExtension == "app" {
                    add(item)
                } else if depth < 2,
                          let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                          values.isDirectory == true, values.isPackage != true {
                    walk(item, depth: depth + 1)
                }
            }
        }

        for path in paths {
            let url = URL(fileURLWithPath: Paths.expandTilde(path))
            if url.pathExtension == "app" {
                if FileManager.default.fileExists(atPath: url.path) { add(url) }
            } else {
                walk(url, depth: 1)
            }
        }
        return result
    }
}
