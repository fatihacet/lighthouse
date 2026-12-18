import AppKit
import Carbon.HIToolbox
import LighthouseCore

/// A borderless panel that takes keyboard focus without activating Lighthouse, so the app you
/// were using stays frontmost and a paste lands back in it, as with Spotlight and Alfred.
final class LauncherPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class LauncherContentView: NSVisualEffectView {
    var onLayout: (() -> Void)?
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// Tracks the latest search so results of a superseded one are dropped (and its scripts stop).
private final class SearchGeneration {
    private let lock = NSLock()
    private var value = 0

    @discardableResult
    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }

    func isCurrent(_ token: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value == token
    }
}

final class LauncherController: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private enum Metrics {
        static let fieldHeight: CGFloat = 62
        static let rowHeight: CGFloat = 48
        static let footerHeight: CGFloat = 26
        static let inset: CGFloat = 8
    }

    private let panel = LauncherPanel()
    private let content = LauncherContentView()
    private let scopePill = NSView()
    private let scopeLabel = NSTextField(labelWithString: "")
    private let searchField = NSTextField()
    private let separator = NSBox()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let previewScroll = NSTextView.scrollableTextView()
    private var previewText: NSTextView { previewScroll.documentView as! NSTextView }
    private let footerLeft = NSTextField(labelWithString: "")
    private let footerRight = NSTextField(labelWithString: "")

    private var registry: ExtensionRegistry
    private var config: LighthouseConfig
    private var items: [ResultItem] = []
    private var scope: String?
    private var previousApp: NSRunningApplication?
    private let generation = SearchGeneration()
    private var keyMonitor: Any?

    var isVisible: Bool { panel.isVisible }

    init(registry: ExtensionRegistry, config: LighthouseConfig) {
        self.registry = registry
        self.config = config
        super.init()
        buildViews()
    }

    func update(registry: ExtensionRegistry, config: LighthouseConfig) {
        self.registry = registry
        self.config = config
        if panel.isVisible { runSearch() }
    }

    // MARK: - Showing and hiding

    /// Opens the launcher, scoped to one extension or for the root search. Pressing the same
    /// hotkey again closes it.
    func toggle(scope: String?) {
        if panel.isVisible, self.scope == scope {
            hide()
        } else {
            show(scope: scope, query: "")
        }
    }

    func show(scope: String?, query: String) {
        if let scope, registry.extension(id: scope) == nil {
            HUD.show("\(scope) is turned off in the config")
            return
        }
        if !panel.isVisible {
            let frontmost = NSWorkspace.shared.frontmostApplication
            previousApp = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? previousApp : frontmost
        }
        self.scope = scope
        let target = scope.flatMap { registry.extension(id: $0) }
        scopeLabel.stringValue = target?.name ?? ""
        scopePill.isHidden = target == nil
        searchField.placeholderString = target?.placeholder ?? "Lighthouse Search"
        searchField.stringValue = query
        items = []
        tableView.reloadData()
        registry.extensions.forEach { $0.prepare() }

        if !panel.isVisible { positionPanel() }
        resizePanel()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectedRange = NSRange(location: (query as NSString).length, length: 0)
        installKeyMonitor()
        runSearch()
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        generation.next() // drop in-flight results
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    // MARK: - Searching

    func controlTextDidChange(_ obj: Notification) {
        runSearch()
    }

    private func runSearch() {
        let token = generation.next()
        let query = searchField.stringValue
        let scope = self.scope
        let registry = self.registry
        let generation = self.generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let results = registry.search(query, scope: scope) { !generation.isCurrent(token) }
            DispatchQueue.main.async {
                guard let self, generation.isCurrent(token) else { return }
                self.show(results: results)
            }
        }
    }

    private func show(results: [ResultItem], keepSelection: Int? = nil) {
        items = results
        tableView.reloadData()
        if !items.isEmpty {
            let row = min(keepSelection ?? 0, items.count - 1)
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
        }
        resizePanel()
        updateDetails()
    }

    // MARK: - Keyboard

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1)
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): moveSelection(by: -visibleRows)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): moveSelection(by: visibleRows)
        case #selector(NSResponder.insertNewline(_:)): performSelected(alternate: false)
        case #selector(NSResponder.insertTab(_:)): autocompleteSelected()
        case #selector(NSResponder.cancelOperation(_:)):
            if searchField.stringValue.isEmpty { hide() } else { setQuery("") }
        default: return false
        }
        return true
    }

    /// ⌘1–⌘9, ⌘↩ and ⌘⌫ arrive as key equivalents rather than text-field commands.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function])
            guard flags == .command else { return event }
            if let characters = event.charactersIgnoringModifiers, let digit = Int(characters), (1...9).contains(digit) {
                if digit - 1 < self.items.count { self.perform(self.items[digit - 1], alternate: false) }
                return nil
            }
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter:
                self.performSelected(alternate: true)
                return nil
            case kVK_Delete:
                if self.deleteSelected() { return nil }
                return event
            default:
                return event
            }
        }
    }

    private var selectedItem: ResultItem? {
        let row = tableView.selectedRow
        return items.indices.contains(row) ? items[row] : nil
    }

    private var visibleRows: Int {
        max(1, config.launcher.maxVisibleResults)
    }

    private func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        let current = max(tableView.selectedRow, 0)
        let row = delta.magnitude == 1
            ? (current + delta + items.count) % items.count // arrows wrap around
            : min(max(current + delta, 0), items.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    private func performSelected(alternate: Bool) {
        if let item = selectedItem { perform(item, alternate: alternate) }
    }

    private func autocompleteSelected() {
        guard let item = selectedItem else { return }
        if let completion = item.autocompletion {
            setQuery(completion)
        } else if case let .autocomplete(text) = item.action {
            setQuery(text)
        }
    }

    private func deleteSelected() -> Bool {
        guard let item = selectedItem, let onDelete = item.onDelete else { return false }
        let row = tableView.selectedRow
        onDelete()
        let token = generation.next()
        let query = searchField.stringValue
        let results = registry.search(query, scope: scope) { false }
        if generation.isCurrent(token) { show(results: results, keepSelection: row) }
        return true
    }

    private func setQuery(_ query: String) {
        searchField.stringValue = query
        searchField.currentEditor()?.selectedRange = NSRange(location: (query as NSString).length, length: 0)
        runSearch()
    }

    @objc private func rowDoubleClicked() {
        let row = tableView.clickedRow
        if items.indices.contains(row) { perform(items[row], alternate: false) }
    }

    private func perform(_ item: ResultItem, alternate: Bool) {
        let action = alternate ? (item.alternateAction ?? item.action) : item.action
        if case let .autocomplete(text) = action {
            setQuery(text)
            return
        }
        let previous = previousApp
        hide()
        ActionPerformer.perform(action, previousApp: previous)
        item.onPerform?()
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: ResultCellView.identifier, owner: nil) as? ResultCellView
            ?? ResultCellView(frame: .zero)
        cell.configure(items[row], index: row)
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ResultRowView()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateDetails()
    }

    /// Footer hints and the preview panel for the selected item.
    private func updateDetails() {
        let item = selectedItem
        var hints: [String] = []
        if let item {
            hints.append("↩ \(item.action.label)")
            if let alternate = item.alternateAction { hints.append("⌘↩ \(alternate.label)") }
            if item.onDelete != nil { hints.append("⌘⌫ Delete") }
            if item.autocompletion != nil { hints.append("⇥ Complete") }
        }
        footerRight.stringValue = hints.joined(separator: "     ")
        if scope != nil || registry.keywordTarget(searchField.stringValue) != nil {
            footerLeft.stringValue = items.isEmpty ? "No results" : "\(items.count) result\(items.count == 1 ? "" : "s")"
        } else {
            footerLeft.stringValue = ""
        }
        previewText.string = item?.preview ?? ""
        previewText.scrollToBeginningOfDocument(nil)
    }

    // MARK: - Layout

    private var showsPreview: Bool {
        items.contains { $0.preview != nil }
    }

    private var showsList: Bool {
        !items.isEmpty || scope != nil || registry.keywordTarget(searchField.stringValue) != nil
    }

    private var listRows: Int {
        showsPreview ? visibleRows : min(items.count, visibleRows)
    }

    private func panelHeight() -> CGFloat {
        guard showsList else { return Metrics.fieldHeight }
        return Metrics.fieldHeight + 1 + Metrics.inset + CGFloat(listRows) * Metrics.rowHeight + Metrics.footerHeight + 4
    }

    private func positionPanel() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let width = CGFloat(config.launcher.width)
        let top = visible.maxY - visible.height * 0.18
        panel.setFrame(NSRect(x: visible.midX - width / 2, y: top - panelHeight(), width: width, height: panelHeight()), display: false)
    }

    private func resizePanel() {
        let frame = panel.frame
        let height = panelHeight()
        let width = CGFloat(config.launcher.width)
        let newFrame = NSRect(x: frame.midX - width / 2, y: frame.maxY - height, width: width, height: height)
        panel.setFrame(newFrame, display: true)
        layoutViews()
        panel.invalidateShadow()
    }

    private func layoutViews() {
        let width = content.bounds.width
        var x: CGFloat = 20
        if !scopePill.isHidden {
            let size = scopeLabel.fittingSize
            scopePill.frame = NSRect(x: x, y: (Metrics.fieldHeight - 24) / 2, width: size.width + 18, height: 24)
            scopeLabel.frame = NSRect(x: 9, y: (24 - size.height) / 2, width: size.width, height: size.height)
            x = scopePill.frame.maxX + 10
        }
        let fieldHeight = searchField.fittingSize.height
        searchField.frame = NSRect(x: x, y: (Metrics.fieldHeight - fieldHeight) / 2, width: width - x - 20, height: fieldHeight)

        let list = showsList
        separator.isHidden = !list
        scrollView.isHidden = !list
        footerLeft.isHidden = !list
        footerRight.isHidden = !list
        previewScroll.isHidden = !(list && showsPreview)
        guard list else { return }

        separator.frame = NSRect(x: 0, y: Metrics.fieldHeight, width: width, height: 1)
        let listTop = Metrics.fieldHeight + 1 + Metrics.inset / 2
        let listHeight = CGFloat(listRows) * Metrics.rowHeight
        let listWidth = showsPreview ? floor(width * 0.48) : width - Metrics.inset * 2
        scrollView.frame = NSRect(x: Metrics.inset, y: listTop, width: listWidth, height: listHeight)
        if showsPreview {
            let previewX = Metrics.inset + listWidth + Metrics.inset
            previewScroll.frame = NSRect(x: previewX, y: listTop + 1, width: width - previewX - Metrics.inset, height: listHeight - 2)
        }
        let footerY = listTop + listHeight + Metrics.inset / 2 + (Metrics.footerHeight - 16) / 2
        footerLeft.frame = NSRect(x: 18, y: footerY, width: 160, height: 16)
        footerRight.frame = NSRect(x: 180, y: footerY, width: width - 180 - 18, height: 16)
    }

    private func buildViews() {
        panel.delegate = self
        panel.contentView = content
        content.material = .popover
        content.blendingMode = .behindWindow
        content.state = .active
        content.wantsLayer = true
        content.layer?.cornerRadius = 14
        content.layer?.masksToBounds = true
        content.layer?.borderWidth = 0.5
        content.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor
        content.onLayout = { [weak self] in self?.layoutViews() }

        scopePill.wantsLayer = true
        scopePill.layer?.cornerRadius = 6
        scopePill.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor
        scopeLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        scopeLabel.textColor = .labelColor
        scopePill.addSubview(scopeLabel)
        scopePill.isHidden = true

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 24, weight: .light)
        searchField.placeholderString = "Lighthouse Search"
        searchField.cell?.isScrollable = true
        searchField.cell?.wraps = false
        searchField.cell?.usesSingleLineMode = true
        searchField.delegate = self

        separator.boxType = .separator

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = Metrics.rowHeight
        tableView.intercellSpacing = .zero
        tableView.backgroundColor = .clear
        tableView.style = .plain
        tableView.selectionHighlightStyle = .regular
        tableView.refusesFirstResponder = true
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        previewScroll.drawsBackground = false
        previewScroll.hasVerticalScroller = true
        previewScroll.autohidesScrollers = true
        previewScroll.wantsLayer = true
        previewScroll.layer?.cornerRadius = 8
        previewScroll.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        previewText.isEditable = false
        previewText.isSelectable = true
        previewText.drawsBackground = false
        previewText.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        previewText.textColor = .labelColor
        previewText.textContainerInset = NSSize(width: 8, height: 10)

        for label in [footerLeft, footerRight] {
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingHead
        }
        footerRight.alignment = .right

        for view in [scopePill, searchField, separator, scrollView, previewScroll, footerLeft, footerRight] {
            content.addSubview(view)
        }
    }
}

/// Carries out result actions after the launcher has closed.
enum ActionPerformer {
    static func perform(_ action: ResultAction, previousApp: NSRunningApplication?) {
        switch action {
        case let .open(url):
            if url.isFileURL, url.pathExtension == "app" {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                    if let error { DispatchQueue.main.async { HUD.show(error.localizedDescription) } }
                }
            } else if !NSWorkspace.shared.open(url) {
                HUD.show("Could not open \(url.isFileURL ? url.path : url.absoluteString)")
            }
        case let .reveal(url):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case let .copy(text):
            TextInserter.copy(text)
            HUD.show("Copied")
        case let .paste(text):
            deliver(text, to: previousApp) { TextInserter.paste(text) }
        case let .insert(request):
            deliver(request.text, to: previousApp) { TextInserter.insert(request) }
        case .autocomplete:
            break
        case let .show(text):
            HUD.show(text.isEmpty ? "Done" : text)
        case let .task(_, work):
            DispatchQueue.global(qos: .userInitiated).async {
                let next = work()
                DispatchQueue.main.async {
                    if let next { perform(next, previousApp: previousApp) }
                }
            }
        }
    }

    /// Pastes or types into the app that was in front before the launcher opened. Without
    /// Accessibility access synthetic keystrokes are dropped, so the text is copied instead.
    private static func deliver(_ text: String, to app: NSRunningApplication?, _ block: @escaping () -> Void) {
        guard Accessibility.isTrusted else {
            TextInserter.copy(text)
            HUD.show("Copied. Allow Lighthouse under Accessibility to paste directly.")
            Accessibility.requestIfNeeded()
            return
        }
        if let app, !app.isActive { app.activate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: block)
    }
}
