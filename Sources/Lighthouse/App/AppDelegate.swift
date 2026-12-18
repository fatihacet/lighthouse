import AppKit
import Carbon
import LighthouseCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let configURL = ConfigLoader.defaultURL
    private var config = LighthouseConfig()
    private var configError: String?
    private var hotkeyProblems: [String] = []
    private var state = AppState.load()

    private let usage = UsageStore(url: Paths.supportDirectory.appendingPathComponent("usage.json"))
    private var clipboardStore: ClipboardStore?
    private var clipboardMonitor: ClipboardMonitor?
    private let expander = SnippetExpander()
    private var launcher: LauncherController!
    private var statusItem: NSStatusItem!
    private var configWatcher: Timer?
    private var configStamp: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            clipboardStore = try ClipboardStore(path: Paths.supportDirectory.appendingPathComponent("clipboard.sqlite").path)
        } catch {
            NSLog("Lighthouse: clipboard history unavailable: \(error)")
        }
        installEditMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        launcher = LauncherController(registry: ExtensionRegistry(extensions: []), config: config)
        loadConfig()
        watchConfig()

        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
        if config.clipboard.enabled || config.snippets.enabled { Accessibility.requestIfNeeded() }
    }

    // MARK: - Config

    private func loadConfig() {
        do {
            config = try ConfigLoader.load(from: configURL)
            configError = nil
        } catch {
            // Keep running with the last good config.
            configError = ConfigLoader.describe(error)
            NSLog("Lighthouse: config error: \(configError!)")
            HUD.show("Lighthouse config error\n\(configError!)", duration: 4)
        }
        configStamp = stamp()
        apply()
    }

    private func apply() {
        applySpotlightShortcut()
        let registry = ExtensionRegistry.make(
            config: config, usage: usage, clipboardStore: clipboardStore,
            configDirectory: configURL.deletingLastPathComponent()
        )
        launcher.update(registry: registry, config: config)
        registerHotkeys()

        if let clipboardStore {
            if clipboardMonitor == nil { clipboardMonitor = ClipboardMonitor(config: config.clipboard, store: clipboardStore) }
            clipboardMonitor?.config = config.clipboard
            clipboardMonitor?.start()
            clipboardMonitor?.purge()
        }
        expander.update(config.snippets)
        LaunchAtLogin.apply(config.launchAtLogin)
        updateStatusIcon()
    }

    /// Editors often save by replacing the file, and the config may be a symlink into a dotfiles
    /// repo, so poll the resolved file's date and size instead of watching a file descriptor.
    private func watchConfig() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let current = self.stamp()
            if current != self.configStamp {
                self.loadConfig()
                if self.configError == nil { HUD.show("Lighthouse config reloaded") }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        configWatcher = timer
    }

    private func stamp() -> String? {
        let url = configURL.resolvingSymlinksInPath()
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return nil }
        return "\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)-\(values.fileSize ?? 0)"
    }

    private func applySpotlightShortcut() {
        let wantsCommandSpace = (try? HotKeySpec.parse(config.hotkeys.launcher)) == (try? HotKeySpec.parse("cmd+space"))
        if config.replaceSpotlightShortcut, wantsCommandSpace {
            if SpotlightShortcut.isEnabled {
                SpotlightShortcut.setEnabled(false)
                state.disabledSpotlightShortcut = true
                state.save()
            }
        } else if state.disabledSpotlightShortcut {
            SpotlightShortcut.setEnabled(true)
            state.disabledSpotlightShortcut = false
            state.save()
        }
    }

    private func registerHotkeys() {
        HotKeyManager.shared.unregisterAll()
        hotkeyProblems = []
        let bindings: [(name: String, text: String, scope: String?)] = [
            ("launcher", config.hotkeys.launcher, nil),
            ("clipboard", config.hotkeys.clipboard, "clipboard"),
            ("emoji", config.hotkeys.emoji, "emoji"),
            ("snippets", config.hotkeys.snippets, "snippets"),
        ]
        for binding in bindings {
            do {
                guard let spec = try HotKeySpec.parse(binding.text) else { continue }
                let registered = HotKeyManager.shared.register(spec) { [weak self] in
                    self?.launcher.toggle(scope: binding.scope)
                }
                if !registered { hotkeyProblems.append("\(spec.displayString) (\(binding.name)) is used by another app") }
            } catch {
                hotkeyProblems.append("hotkeys.\(binding.name): \(error)")
            }
        }
    }

    // MARK: - Menu bar

    private func updateStatusIcon() {
        let problem = configError != nil || !hotkeyProblems.isEmpty
        if problem {
            let image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Lighthouse")
            image?.isTemplate = true
            statusItem.button?.image = image
        } else {
            statusItem.button?.image = StatusIcon.make()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult
        func add(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
            return item
        }
        func note(_ text: String) {
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        // Real key equivalents so the menu draws them right-aligned. They only fire while the menu
        // is open, and run the same action as the global hotkey.
        var openItems: [(String, String, Selector)] = [("Open Lighthouse", config.hotkeys.launcher, #selector(openLauncher))]
        if config.clipboard.enabled { openItems.append(("Clipboard History", config.hotkeys.clipboard, #selector(openClipboard))) }
        if config.emoji.enabled { openItems.append(("Emoji", config.hotkeys.emoji, #selector(openEmoji))) }
        if config.snippets.enabled { openItems.append(("Snippets", config.hotkeys.snippets, #selector(openSnippets))) }
        for (title, hotkey, action) in openItems {
            let item = add(title, action)
            guard let spec = (try? HotKeySpec.parse(hotkey)) ?? nil, let key = spec.menuKeyEquivalent else { continue }
            item.keyEquivalent = key
            var mask: NSEvent.ModifierFlags = []
            if spec.modifiers & UInt32(cmdKey) != 0 { mask.insert(.command) }
            if spec.modifiers & UInt32(shiftKey) != 0 { mask.insert(.shift) }
            if spec.modifiers & UInt32(optionKey) != 0 { mask.insert(.option) }
            if spec.modifiers & UInt32(controlKey) != 0 { mask.insert(.control) }
            item.keyEquivalentModifierMask = mask
        }
        menu.addItem(.separator())

        if let configError { note("⚠️ Config: \(configError)") }
        for problem in hotkeyProblems { note("⚠️ \(problem)") }
        if !Accessibility.isTrusted {
            add("⚠️ Allow Accessibility (paste, snippets)…", #selector(openAccessibility))
        }
        if config.snippets.enabled, !config.snippets.items.isEmpty, Accessibility.isTrusted, !expander.isRunning {
            note("⚠️ Snippet expansion is not running")
        }
        if configError != nil || !hotkeyProblems.isEmpty || !Accessibility.isTrusted { menu.addItem(.separator()) }

        let configMenu = NSMenu()
        for (title, action, key) in [
            ("Edit Config…", #selector(editConfig), ","),
            ("Show Config in Finder", #selector(revealConfig), ""),
            ("Reload Config", #selector(reloadConfig), ""),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            configMenu.addItem(item)
        }
        add("Config", nil).submenu = configMenu

        if clipboardStore != nil {
            let clearMenu = NSMenu()
            for minutes in [1, 5, 15] {
                let item = NSMenuItem(
                    title: minutes == 1 ? "Last 1 Minute" : "Last \(minutes) Minutes",
                    action: #selector(clearRecentClipboard(_:)), keyEquivalent: ""
                )
                item.tag = minutes
                item.target = self
                clearMenu.addItem(item)
            }
            clearMenu.addItem(.separator())
            let all = NSMenuItem(title: "All History…", action: #selector(clearClipboard), keyEquivalent: "")
            all.target = self
            clearMenu.addItem(all)
            add("Clear Clipboard History", nil).submenu = clearMenu
        }
        menu.addItem(.separator())
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        note("Lighthouse \(version)")
        add("Quit Lighthouse", #selector(quit), key: "q")
    }

    @objc private func openLauncher() { launcher.show(scope: nil, query: "") }
    @objc private func openClipboard() { launcher.show(scope: "clipboard", query: "") }
    @objc private func openEmoji() { launcher.show(scope: "emoji", query: "") }
    @objc private func openSnippets() { launcher.show(scope: "snippets", query: "") }
    @objc private func openAccessibility() {
        Accessibility.requestIfNeeded()
        Accessibility.openSettings()
    }

    @objc private func editConfig() {
        let url = configURL
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @objc private func revealConfig() { NSWorkspace.shared.activateFileViewerSelecting([configURL]) }

    @objc private func reloadConfig() {
        loadConfig()
        HUD.show(configError.map { "Config error\n\($0)" } ?? "Lighthouse config reloaded")
    }

    @objc private func clearRecentClipboard(_ sender: NSMenuItem) {
        let deleted = clipboardStore?.delete(since: Date().addingTimeInterval(-Double(sender.tag) * 60)) ?? 0
        let span = sender.tag == 1 ? "1 minute" : "\(sender.tag) minutes"
        HUD.show(deleted == 1 ? "Deleted 1 item from the last \(span)" : "Deleted \(deleted) items from the last \(span)")
    }

    @objc private func clearClipboard() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "All \(clipboardStore?.count ?? 0) items will be deleted. This cannot be undone."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { clipboardStore?.deleteAll() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - URL scheme

    /// lighthouse://toggle, lighthouse://clipboard, lighthouse://emoji, lighthouse://snippets,
    /// lighthouse://search?q=<query>, lighthouse://reload — for scripts and other launchers.
    @objc private func handleURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let components = URLComponents(string: text) else { return }
        let query = components.queryItems?.first { $0.name == "q" }?.value ?? ""
        switch components.host ?? "" {
        case "toggle": launcher.toggle(scope: nil)
        case "search": launcher.show(scope: nil, query: query)
        case "clipboard": launcher.show(scope: "clipboard", query: query)
        case "emoji": launcher.show(scope: "emoji", query: query)
        case "snippets": launcher.show(scope: "snippets", query: query)
        case "reload": reloadConfig()
        default: NSLog("Lighthouse: unknown URL \(text)")
        }
    }

    /// Accessory apps have no menu bar, but ⌘X/⌘C/⌘V/⌘A/⌘Z in the search field are routed
    /// through the main menu, so give it a hidden Edit menu.
    private func installEditMenu() {
        let mainMenu = NSMenu()
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }
}
