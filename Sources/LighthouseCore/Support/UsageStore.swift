import Foundation

/// Counts how often each result is chosen so frequent picks rank higher, the way Alfred learns.
/// Thread-safe; persisted as a small JSON file.
public final class UsageStore {
    private struct Entry: Codable {
        var count: Int
        var lastUsed: Date
    }

    private let url: URL?
    private let lock = NSLock()
    /// Serial, so an older snapshot never overwrites a newer one.
    private let saveQueue = DispatchQueue(label: "lighthouse.usage-store", qos: .utility)
    private var entries: [String: Entry] = [:]

    /// Pass nil to keep counts in memory only (tests).
    public init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = decoded
        }
    }

    public func record(_ key: String, now: Date = Date()) {
        lock.lock()
        var entry = entries[key] ?? Entry(count: 0, lastUsed: now)
        entry.count += 1
        entry.lastUsed = now
        entries[key] = entry
        let snapshot = entries
        lock.unlock()
        save(snapshot)
    }

    public func count(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]?.count ?? 0
    }

    /// Added to a match score: enough to lift a frequently used app above a slightly better text match.
    public func boost(_ key: String) -> Int {
        min(count(key) * 25, 300)
    }

    /// Keys with the given prefix, most recently used first.
    public func recentKeys(prefix: String, limit: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries.filter { $0.key.hasPrefix(prefix) }
            .sorted { $0.value.lastUsed > $1.value.lastUsed }
            .prefix(limit)
            .map(\.key)
    }

    private func save(_ snapshot: [String: Entry]) {
        guard let url else { return }
        saveQueue.async {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }
}
