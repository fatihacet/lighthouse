import AppKit
import Carbon.HIToolbox
import LighthouseCore

/// Posts synthetic keystrokes. Every event is tagged so the snippet watcher ignores its own typing.
enum KeyboardSynth {
    static let marker: Int64 = 0x4C48_5345 // "LHSE"

    static func press(_ keyCode: Int, flags: CGEventFlags = [], times: Int = 1) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for _ in 0..<max(times, 0) {
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: isDown)
                else { continue }
                event.flags = flags
                post(event)
            }
        }
    }

    static func pasteShortcut() {
        press(kVK_ANSI_V, flags: .maskCommand)
    }

    /// Types text as Unicode keystrokes, in chunks the system accepts; newlines become Return.
    static func type(_ text: String) {
        let source = CGEventSource(stateID: .combinedSessionState)
        var chunk: [UniChar] = []

        func flush() {
            guard !chunk.isEmpty else { return }
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown) else { continue }
                event.flags = []
                chunk.withUnsafeBufferPointer { buffer in
                    event.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
                }
                post(event)
            }
            chunk.removeAll()
        }

        for character in text {
            if character.isNewline {
                flush()
                press(kVK_Return)
                continue
            }
            let units = Array(String(character).utf16)
            if chunk.count + units.count > 16 { flush() }
            chunk += units
        }
        flush()
    }

    private static func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        event.post(tap: .cghidEventTap)
    }
}

/// Puts text into the frontmost app.
enum TextInserter {
    /// Pastes `text` and leaves it on the clipboard (clipboard history picks it up as the newest item).
    static func paste(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        KeyboardSynth.pasteShortcut()
    }

    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Inserts text without leaving a trace in the clipboard or its history.
    static func insert(_ request: InsertRequest) {
        switch request.method {
        case .type:
            KeyboardSynth.type(request.text)
            moveCaret(request.cursorOffset)
        case .paste:
            let snapshot = PasteboardSnapshot.take()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let item = NSPasteboardItem()
            item.setString(request.text, forType: .string)
            item.setData(Data(), forType: NSPasteboard.PasteboardType(ClipboardFilter.lighthouseTransientType))
            pasteboard.writeObjects([item])
            let changeCount = pasteboard.changeCount
            KeyboardSynth.pasteShortcut()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { moveCaret(request.cursorOffset) }
            // Give the target app time to read the clipboard, then put the old contents back
            // unless something else has been copied meanwhile.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if pasteboard.changeCount == changeCount { snapshot.restore() }
            }
        }
    }

    private static func moveCaret(_ offset: Int) {
        if offset > 0 { KeyboardSynth.press(kVK_LeftArrow, times: offset) }
    }
}

/// A copy of every item and type on the clipboard, so it can be put back after a temporary paste.
struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    static func take() -> PasteboardSnapshot {
        let items = NSPasteboard.general.pasteboardItems?.map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        } ?? []
        return PasteboardSnapshot(items: items)
    }

    /// Restores the contents, marked transient so the clipboard history does not record them again.
    func restore() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: type) }
            return item
        }
        restored[0].setData(Data(), forType: NSPasteboard.PasteboardType(ClipboardFilter.lighthouseTransientType))
        pasteboard.writeObjects(restored)
    }
}
