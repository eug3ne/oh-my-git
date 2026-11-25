import AppKit
import Foundation

/// Carbon hotkey modifier bit values (identical to HIToolbox's
/// cmdKey/shiftKey/optionKey/controlKey), defined locally so the Kit
/// never has to import Carbon.
public enum HotKeyModifier {
    public static let command: UInt32 = 0x0100
    public static let shift: UInt32 = 0x0200
    public static let option: UInt32 = 0x0800
    public static let control: UInt32 = 0x1000
}

/// Formatting and conversion helpers for global hotkeys.
public enum HotKeyFormatter {

    /// "⌘⇧Space"-style label for a hotkey.
    public static func label(keyCode: UInt32, modifiers: UInt32) -> String {
        var symbols = ""
        if modifiers & HotKeyModifier.control != 0 { symbols += "⌃" }
        if modifiers & HotKeyModifier.option != 0 { symbols += "⌥" }
        if modifiers & HotKeyModifier.shift != 0 { symbols += "⇧" }
        if modifiers & HotKeyModifier.command != 0 { symbols += "⌘" }
        return symbols + keyName(for: keyCode)
    }

    /// NSEvent modifier flags → Carbon hotkey modifier bits.
    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= HotKeyModifier.command }
        if flags.contains(.shift) { carbon |= HotKeyModifier.shift }
        if flags.contains(.option) { carbon |= HotKeyModifier.option }
        if flags.contains(.control) { carbon |= HotKeyModifier.control }
        return carbon
    }

    /// Names for the ANSI key codes that make sense as hotkeys.
    public static func keyName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 49: return "Space"
        case 36: return "Return"
        case 48: return "Tab"
        case 51: return "Delete"
        case 53: return "Esc"
        case 0...25:
            if let scalar = UnicodeScalar(65 + keyCode) { // A-Z
                return String(Character(scalar))
            }
            return "Key \(keyCode)"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 29: return "0"
        case 43: return ","
        case 47: return "."
        case 27: return "-"
        case 24: return "="
        case 33: return "["
        case 30: return "]"
        case 39: return ";"
        case 41: return "'"
        case 42: return "\\"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default: return "Key \(keyCode)"
        }
    }
}
