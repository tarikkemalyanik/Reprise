import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// The identity of a global shortcut: one non-modifier key plus an exact set of
/// Carbon modifiers. Carbon hotkeys fire only on an exact modifier match, so
/// ⌘F6 and F6 are different chords.
struct HotkeyChord: Hashable, Sendable {
    var keyCode: UInt16
    /// Carbon modifier mask (`cmdKey | shiftKey | optionKey | controlKey`).
    var modifiers: UInt32

    static let carbonCommand = UInt32(cmdKey)
    static let carbonShift = UInt32(shiftKey)
    static let carbonOption = UInt32(optionKey)
    static let carbonControl = UInt32(controlKey)
    static let supportedModifiers = carbonCommand | carbonShift | carbonOption | carbonControl

    /// Converts live event flags into the Carbon mask used for registration.
    /// Fn, Caps Lock, and the numeric-pad bit are ignored: macOS sets them on
    /// F-keys and arrows automatically, and Carbon does not match on them.
    static func carbonModifiers(from flags: CGEventFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.maskCommand) { mask |= carbonCommand }
        if flags.contains(.maskShift) { mask |= carbonShift }
        if flags.contains(.maskAlternate) { mask |= carbonOption }
        if flags.contains(.maskControl) { mask |= carbonControl }
        return mask
    }

    /// Physical modifier keys (left/right Command, Shift, Option, Control, Fn).
    /// Caps Lock is latched rather than held, so it is deliberately excluded.
    static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 58, 59, 60, 61, 62, 63]

    /// F1–F20. These are the only keys allowed without a modifier, because a
    /// bare letter or digit would be swallowed system-wide by Carbon.
    static let functionKeyNames: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
        80: "F19", 90: "F20",
    ]

    var isFunctionKey: Bool { Self.functionKeyNames[keyCode] != nil }
    var isModifierKey: Bool { Self.modifierKeyCodes.contains(keyCode) || keyCode == 57 }

    /// ⌃⌥⇧⌘, in Apple's canonical menu order.
    var modifierSymbols: String {
        var s = ""
        if modifiers & Self.carbonControl != 0 { s += "⌃" }
        if modifiers & Self.carbonOption != 0 { s += "⌥" }
        if modifiers & Self.carbonShift != 0 { s += "⇧" }
        if modifiers & Self.carbonCommand != 0 { s += "⌘" }
        return s
    }
}

/// A user-assigned global shortcut plus its display label.
struct HotkeyBinding: Codable, Equatable, Sendable {
    var keyCode: UInt32
    /// Carbon modifier mask. Absent in files written before combo support,
    /// which decode as 0 so existing F-key assignments keep working.
    var modifiers: UInt32 = 0
    var name: String

    var chord: HotkeyChord {
        HotkeyChord(keyCode: UInt16(truncatingIfNeeded: keyCode),
                    modifiers: modifiers & HotkeyChord.supportedModifiers)
    }

    /// Whether two bindings would register the same Carbon hotkey.
    func conflicts(with other: HotkeyBinding) -> Bool {
        chord == other.chord
    }

    /// Builds a binding from a captured key press. `characters` is the key's
    /// unmodified character in the active keyboard layout, so a Turkish-Q `ı`
    /// key is labelled `I`, not by its US position.
    init(keyCode: UInt16, modifiers: UInt32, characters: String?) {
        let captured = HotkeyChord(keyCode: keyCode, modifiers: modifiers & HotkeyChord.supportedModifiers)
        self.keyCode = UInt32(keyCode)
        self.modifiers = captured.modifiers
        self.name = captured.modifierSymbols + Self.keyName(keyCode: keyCode, characters: characters)
    }

    init(keyCode: UInt32, modifiers: UInt32 = 0, name: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.name = name
    }

    enum CodingKeys: String, CodingKey { case keyCode, modifiers, name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try c.decode(UInt32.self, forKey: .keyCode)
        modifiers = try c.decodeIfPresent(UInt32.self, forKey: .modifiers) ?? 0
        name = try c.decode(String.self, forKey: .name)
    }

    /// Why this chord cannot be used as a global shortcut, or nil if it can.
    var validationError: String? {
        let chord = self.chord
        if chord.isModifierKey { return "Press a key together with the modifiers." }
        let hasStrongModifier = chord.modifiers
            & (HotkeyChord.carbonCommand | HotkeyChord.carbonOption | HotkeyChord.carbonControl) != 0
        if !chord.isFunctionKey && !hasStrongModifier {
            return "Add ⌘ or ⌃ — a bare key would be blocked in every app."
        }
        // Since macOS 15, global hotkeys whose only modifiers are ⌥ or ⌥⇧ are
        // refused by the system (they could be used to capture typed text).
        let optionShift = HotkeyChord.carbonOption | HotkeyChord.carbonShift
        if !chord.isFunctionKey,
           chord.modifiers & HotkeyChord.carbonOption != 0,
           chord.modifiers & ~optionShift == 0 {
            if #available(macOS 15.0, *) {
                return "macOS doesn't allow shortcuts with only ⌥ or ⌥⇧ — add ⌘ or ⌃."
            }
        }
        return nil
    }

    private static let specialKeyNames: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 114: "Help",
        115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    private static let keypadKeyCodes: Set<UInt16> = [
        65, 67, 69, 71, 75, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92,
    ]

    static func keyName(keyCode: UInt16, characters: String?) -> String {
        if let name = HotkeyChord.functionKeyNames[keyCode] { return name }
        if let name = specialKeyNames[keyCode] { return name }
        let trimmed = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scalar = trimmed.unicodeScalars.first,
              trimmed.unicodeScalars.count == 1,
              !CharacterSet.controlCharacters.contains(scalar),
              // AppKit reports navigation/function keys as private-use scalars.
              !(0xF700...0xF8FF).contains(scalar.value) else {
            return "#\(keyCode)"
        }
        let label = trimmed.uppercased()
        return keypadKeyCodes.contains(keyCode) ? "Num" + label : label
    }
}
