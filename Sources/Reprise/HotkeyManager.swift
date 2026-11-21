import Cocoa
import Carbon.HIToolbox

/// Registers global hotkeys via Carbon. Survives app activation state changes.
final class HotkeyManager {
    static let shared = HotkeyManager()

    private struct Spec {
        let keyCode: UInt32
        let modifiers: UInt32
    }

    private static let signature: OSType = 0x52505253 /* "RPRS" */
    private static let probeSignature: OSType = 0x544B5950 /* "TKYP" */

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var specs: [UInt32: Spec] = [:]
    private var suppressedKeys: Set<UInt32> = []
    private var interruptingModifiers: Set<UInt16> = []
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?
    /// While > 0 (a shortcut field is capturing), every hotkey is unregistered
    /// from Carbon so the press reaches the field instead of firing an action.
    private var suspendCount = 0

    private init() {
        installHandler()
    }

    private func installHandler() {
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, _ -> OSStatus in
                guard let eventRef else { return noErr }
                var hkID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                if status == noErr, hkID.signature == HotkeyManager.signature {
                    let manager = HotkeyManager.shared
                    if manager.suspendCount == 0, let key = manager.specs[hkID.id]?.keyCode {
                        if GetEventKind(eventRef) == UInt32(kEventHotKeyReleased) {
                            manager.suppressedKeys.remove(key)
                        } else if manager.suppressedKeys.contains(key) || manager.shouldSuppressControlAction {
                            manager.suppressedKeys.insert(key)
                        } else {
                            manager.handlers[hkID.id]?()
                        }
                    }
                }
                return noErr
            },
            specs.count, &specs, nil, &eventHandler
        )
    }

    /// Registers a global hotkey. Returns nil when Carbon refuses the chord.
    /// While suspended the chord is stored and registered on resume.
    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32 = 0, handler: @escaping () -> Void) -> UInt32? {
        let id = nextID
        nextID += 1
        let spec = Spec(keyCode: keyCode, modifiers: modifiers)
        if suspendCount == 0 {
            guard let ref = registerRef(id: id, spec: spec) else { return nil }
            refs[id] = ref
        }
        handlers[id] = handler
        specs[id] = spec
        return id
    }

    private func registerRef(id: UInt32, spec: Spec) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            spec.keyCode,
            spec.modifiers,
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        return status == noErr ? ref : nil
    }

    func unregister(_ id: UInt32) {
        if let ref = refs[id] { UnregisterEventHotKey(ref) }
        refs.removeValue(forKey: id)
        handlers.removeValue(forKey: id)
        if let spec = specs.removeValue(forKey: id) { suppressedKeys.remove(spec.keyCode) }
    }

    /// Temporarily release every chord so a shortcut field can capture any
    /// key press, including ones Reprise itself has registered.
    func suspendAll() {
        suspendCount += 1
        guard suspendCount == 1 else { return }
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }

    func resumeAll() {
        guard suspendCount > 0 else { return }
        suspendCount -= 1
        guard suspendCount == 0 else { return }
        for (id, spec) in specs {
            if let ref = registerRef(id: id, spec: spec) { refs[id] = ref }
        }
    }

    /// Best-effort check that no other app holds this chord exclusively.
    /// System-reserved shortcuts (e.g. ⌘Space for Spotlight) may still pass
    /// here yet never reach Reprise.
    func isAvailable(keyCode: UInt32, modifiers: UInt32) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            EventHotKeyID(signature: Self.probeSignature, id: 0),
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &ref
        )
        guard status == noErr, let ref else { return false }
        UnregisterEventHotKey(ref)
        return true
    }

    /// The same physical press that interrupted playback must not subsequently
    /// start another macro when Carbon delivers its hotkey notification.
    func suppressUntilRelease(keyCode: UInt32) {
        if specs.values.contains(where: { $0.keyCode == keyCode }) { suppressedKeys.insert(keyCode) }
    }

    func suppressWhileModifierHeld(keyCode: UInt16) {
        // Caps Lock is latched, so it is not a held shortcut prefix.
        if keyCode != 57 { interruptingModifiers.insert(keyCode) }
    }

    /// Fn or Command can interrupt playback before the main key in a shortcut
    /// arrives. Do not let the rest of that same chord restart playback/capture.
    var shouldSuppressControlAction: Bool {
        interruptingModifiers = interruptingModifiers.filter {
            CGEventSource.keyState(.hidSystemState, key: $0)
        }
        return !interruptingModifiers.isEmpty
    }

    var registeredKeyCodes: Set<UInt16> {
        Set(specs.values.compactMap { UInt16(exactly: $0.keyCode) })
    }

    func unregisterAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        handlers.removeAll()
        specs.removeAll()
        suppressedKeys.removeAll()
        interruptingModifiers.removeAll()
    }
}

/// Common Carbon key codes used by Reprise.
enum KeyCode {
    static let f1: UInt32 = 122
    static let f2: UInt32 = 120
    static let f3: UInt32 = 99
    static let f4: UInt32 = 118
    static let f5: UInt32 = 96
    static let f6: UInt32 = 97
    static let f7: UInt32 = 98
    static let f8: UInt32 = 100
    static let f9: UInt32 = 101
    static let f10: UInt32 = 109
    static let f11: UInt32 = 103
    static let f12: UInt32 = 111
}
