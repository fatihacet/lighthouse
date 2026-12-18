import AppKit
import LighthouseCore

/// Watches the general pasteboard and records text copies. macOS has no clipboard-change
/// notification, so this polls `changeCount`, which is cheap.
final class ClipboardMonitor {
    var config: LighthouseConfig.Clipboard
    private let store: ClipboardStore
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var pollTimer: Timer?
    private var purgeTimer: Timer?
    private let queue = DispatchQueue(label: "lighthouse.clipboard-monitor", qos: .utility)

    init(config: LighthouseConfig.Clipboard, store: ClipboardStore) {
        self.config = config
        self.store = store
    }

    func start() {
        guard pollTimer == nil else { return }
        let poll = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(poll, forMode: .common)
        pollTimer = poll
        let hourly = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.purge() }
        RunLoop.main.add(hourly, forMode: .common)
        purgeTimer = hourly
        purge()
    }

    /// Drops items older than the retention period.
    func purge() {
        let cutoff = Date().addingTimeInterval(-Double(max(config.retentionDays, 1)) * 86_400)
        queue.async { [store] in store.purge(olderThan: cutoff) }
    }

    private func check() {
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount

        let types = pasteboard.types?.map(\.rawValue) ?? []
        let text = pasteboard.string(forType: .string)
        // The copy came from the app in front when it changed.
        let source = NSWorkspace.shared.frontmostApplication
        guard ClipboardFilter.shouldRecord(
            text: text, types: types, sourceBundleID: source?.bundleIdentifier, config: config
        ), let text else { return }
        let bundleID = source?.bundleIdentifier
        let name = source?.localizedName
        queue.async { [store] in store.add(text, sourceBundleID: bundleID, sourceName: name) }
    }
}
