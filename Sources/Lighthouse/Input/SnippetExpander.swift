import AppKit
import Carbon.HIToolbox
import LighthouseCore

/// System-wide text expander: watches keystrokes with a listen-only event tap and, when the
/// typed text ends with a snippet trigger, deletes the trigger and inserts the expansion.
/// Needs Accessibility access. Password fields use secure input, which hides keystrokes from
/// event taps, so nothing typed there is ever seen.
final class SnippetExpander {
    private var config = LighthouseConfig.Snippets()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retryTimer: Timer?
    private var buffer = TypedBuffer(capacity: 64)
    private var triggers: [String] = []

    var isRunning: Bool { tap != nil }

    func update(_ config: LighthouseConfig.Snippets) {
        self.config = config
        triggers = config.items.map(\.trigger).filter { !$0.isEmpty }
        buffer.reset()
        if config.enabled, !triggers.isEmpty { start() } else { stop() }
    }

    func start() {
        guard tap == nil else { return }
        guard Accessibility.isTrusted, installTap() else {
            // Keep trying until Accessibility access is granted.
            if retryTimer == nil {
                retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                    guard let self, Accessibility.isTrusted, self.installTap() else { return }
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                }
            }
            return
        }
    }

    func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func installTap() -> Bool {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            if let userInfo {
                Unmanaged<SnippetExpander>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            NSLog("Lighthouse: could not create the keyboard event tap")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            buffer.reset()
            return
        case .keyDown:
            break
        default:
            // A click moves the caret somewhere else.
            buffer.reset()
            return
        }
        if event.getIntegerValueField(.eventSourceUserData) == KeyboardSynth.marker { return }

        let flags = event.flags
        if flags.contains(.maskCommand) || flags.contains(.maskControl) {
            buffer.reset()
            return
        }
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch keyCode {
        case kVK_Delete:
            buffer.deleteBackward()
            return
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab, kVK_Escape, kVK_ForwardDelete,
             kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
             kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown:
            buffer.reset()
            return
        default:
            break
        }

        var length = 0
        var characters = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: characters.count, actualStringLength: &length, unicodeString: &characters)
        guard length > 0 else { return }
        buffer.append(String(utf16CodeUnits: characters, count: length))

        guard let trigger = buffer.match(triggers),
              let snippet = config.items.first(where: { $0.trigger == trigger })
        else { return }
        buffer.reset()
        if let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           ClipboardFilter.matches(frontmost, patterns: config.excludedApps) { return }
        // Let the trigger's last keystroke reach the app before deleting it.
        DispatchQueue.main.async { [config] in
            KeyboardSynth.press(kVK_Delete, times: trigger.count)
            let rendered = SnippetRenderer.render(
                snippet.expansion, clipboard: NSPasteboard.general.string(forType: .string)
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                TextInserter.insert(InsertRequest(
                    text: rendered.text, method: config.insertMethod, cursorOffset: rendered.cursorOffset
                ))
            }
        }
    }
}
