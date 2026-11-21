import Carbon.HIToolbox
import CoreGraphics

/// Excludes the recorder's control keystrokes without pausing other input.
/// A suppressed press keeps its matching release suppressed even if a command
/// hides Reprise before that release reaches the recording tap.
///
/// Shortcuts are matched as exact chords: with ⌃⌥K assigned, ⌃⌥K is excluded
/// but a plain K typed during the recording is kept.
struct RecordingKeyboardFilter {
    var ignoredHotkeys: Set<HotkeyChord> = []
    private var suppressedKeys: Set<UInt16> = []

    mutating func reset(heldKeys: Set<UInt16>) {
        let heldShortcutKeys = heldKeys.intersection(ignoredHotkeys.map(\.keyCode))
        suppressedKeys = heldShortcutKeys

        let commandKeys: Set<UInt16> = [UInt16(kVK_Command), UInt16(kVK_RightCommand)]
        let heldCommandKeys = heldKeys.intersection(commandKeys)
        if heldKeys.contains(UInt16(kVK_ANSI_R)), !heldCommandKeys.isEmpty {
            // With the countdown disabled, capture may begin before the user
            // releases the native New Recording command (⌘R).
            suppressedKeys.insert(UInt16(kVK_ANSI_R))
            suppressedKeys.formUnion(heldCommandKeys)
        }
        if !heldShortcutKeys.isEmpty {
            // The shortcut that started capture may still be held, modifiers
            // (and Fn on laptop F-keys) included. Keep their releases out.
            suppressedKeys.formUnion(heldKeys.intersection(HotkeyChord.modifierKeyCodes))
        }
    }

    mutating func shouldIgnore(type: CGEventType, keyCode: UInt16,
                               appIsActive: Bool, keyIsDown: Bool,
                               flags: CGEventFlags = []) -> Bool {
        switch type {
        case .keyDown:
            let chord = HotkeyChord(keyCode: keyCode, modifiers: HotkeyChord.carbonModifiers(from: flags))
            if ignoredHotkeys.contains(chord) || appIsActive || suppressedKeys.contains(keyCode) {
                suppressedKeys.insert(keyCode)
                return true
            }
        case .keyUp:
            let suppressed = suppressedKeys.remove(keyCode) != nil
            return appIsActive || suppressed
        case .flagsChanged:
            let suppressed = suppressedKeys.contains(keyCode)
            if keyIsDown {
                if appIsActive { suppressedKeys.insert(keyCode) }
            } else {
                suppressedKeys.remove(keyCode)
            }
            return appIsActive || suppressed
        default:
            break
        }
        return false
    }
}
