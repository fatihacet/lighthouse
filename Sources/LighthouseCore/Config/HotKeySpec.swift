import Carbon.HIToolbox
import Foundation

/// A global shortcut parsed from config text such as "cmd+shift+v". Key codes are positional
/// (ANSI layout), so "cmd+shift+v" means the key where V sits on a US keyboard.
public struct HotKeySpec: Hashable, Sendable {
    public let keyCode: UInt32
    /// Carbon modifier mask (cmdKey, shiftKey, optionKey, controlKey).
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case unknownModifier(String)
        case unknownKey(String)
        case missingKey
        case missingModifier

        public var description: String {
            switch self {
            case let .unknownModifier(name): return "unknown modifier \"\(name)\" (use cmd, shift, alt, ctrl)"
            case let .unknownKey(name): return "unknown key \"\(name)\""
            case .missingKey: return "no key after the modifiers"
            case .missingModifier: return "needs at least one modifier, e.g. cmd+\u{2026}"
            }
        }
    }

    /// Returns nil for an empty string, which disables the shortcut.
    public static func parse(_ text: String) throws -> HotKeySpec? {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 1, parts[0].isEmpty { return nil }

        // "cmd++" ends in two empty parts: the key is "+" itself, which we don't support.
        guard let keyName = parts.last, !keyName.isEmpty else { throw ParseError.missingKey }
        var modifiers: UInt32 = 0
        for name in parts.dropLast() {
            guard let flag = modifierNames[name] else { throw ParseError.unknownModifier(name) }
            modifiers |= flag
        }
        if let modifierOnly = modifierNames[keyName], modifierOnly != 0 { throw ParseError.missingKey }
        guard let keyCode = keyCodes[keyName] else { throw ParseError.unknownKey(keyName) }
        if modifiers == 0, !functionKeys.contains(keyCode) { throw ParseError.missingModifier }
        return HotKeySpec(keyCode: keyCode, modifiers: modifiers)
    }

    /// e.g. "⌃⌘Space".
    public var displayString: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        let name = Self.displayNames[keyCode]
            ?? Self.keyCodes.first { $0.value == keyCode && $0.key.count == 1 }?.key.uppercased()
            ?? "#\(keyCode)"
        return result + name
    }

    /// The character an `NSMenuItem.keyEquivalent` needs to show this key, so menus can draw the
    /// shortcut natively (right-aligned). nil for keys menus can't show.
    public var menuKeyEquivalent: String? {
        let special: [Int: UInt32] = [
            kVK_Space: 0x20, kVK_Return: 0x0D, kVK_Tab: 0x09, kVK_Escape: 0x1B, kVK_Delete: 0x08,
            kVK_ForwardDelete: 0xF728, kVK_UpArrow: 0xF700, kVK_DownArrow: 0xF701, kVK_LeftArrow: 0xF702,
            kVK_RightArrow: 0xF703, kVK_Home: 0xF729, kVK_End: 0xF72B, kVK_PageUp: 0xF72C, kVK_PageDown: 0xF72D,
        ]
        if let scalar = special.first(where: { UInt32($0.key) == keyCode })?.value {
            return Unicode.Scalar(scalar).map { String(Character($0)) }
        }
        let functionCodes = [
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        ]
        if let index = functionCodes.firstIndex(where: { UInt32($0) == keyCode }) {
            return Unicode.Scalar(0xF704 + UInt32(index)).map { String(Character($0)) }
        }
        return Self.keyCodes.first { $0.value == keyCode && $0.key.count == 1 }?.key
    }

    private static let modifierNames: [String: UInt32] = [
        "cmd": UInt32(cmdKey), "command": UInt32(cmdKey), "⌘": UInt32(cmdKey),
        "shift": UInt32(shiftKey), "⇧": UInt32(shiftKey),
        "alt": UInt32(optionKey), "opt": UInt32(optionKey), "option": UInt32(optionKey), "⌥": UInt32(optionKey),
        "ctrl": UInt32(controlKey), "control": UInt32(controlKey), "⌃": UInt32(controlKey),
    ]

    private static let functionKeys: Set<UInt32> = Set([
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ].map(UInt32.init))

    private static let displayNames: [UInt32: String] = [
        UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥", UInt32(kVK_Escape): "⎋",
        UInt32(kVK_Delete): "⌫", UInt32(kVK_ForwardDelete): "⌦", UInt32(kVK_LeftArrow): "←",
        UInt32(kVK_RightArrow): "→", UInt32(kVK_UpArrow): "↑", UInt32(kVK_DownArrow): "↓",
    ]

    static let keyCodes: [String: UInt32] = {
        var table: [String: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
            "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
            "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
            "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
            "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
            "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "-": kVK_ANSI_Minus, "minus": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "equal": kVK_ANSI_Equal,
            "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket, "\\": kVK_ANSI_Backslash,
            ";": kVK_ANSI_Semicolon, "semicolon": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, "quote": kVK_ANSI_Quote,
            ",": kVK_ANSI_Comma, "comma": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "period": kVK_ANSI_Period,
            "/": kVK_ANSI_Slash, "slash": kVK_ANSI_Slash, "`": kVK_ANSI_Grave, "grave": kVK_ANSI_Grave,
            "space": kVK_Space, "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab,
            "escape": kVK_Escape, "esc": kVK_Escape, "delete": kVK_Delete, "backspace": kVK_Delete,
            "forwarddelete": kVK_ForwardDelete, "left": kVK_LeftArrow, "right": kVK_RightArrow,
            "up": kVK_UpArrow, "down": kVK_DownArrow, "home": kVK_Home, "end": kVK_End,
            "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        ]
        let functionCodes = [
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        ]
        for (index, code) in functionCodes.enumerated() { table["f\(index + 1)"] = code }
        return table.mapValues(UInt32.init)
    }()
}
