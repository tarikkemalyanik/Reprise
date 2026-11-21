import Cocoa
import Carbon.HIToolbox

/// Global hotkeys, delivered by one of two mechanisms — never both at once:
///
/// • **Event tap** (when Accessibility is granted, which playback needs anyway):
///   matches the key code exactly as the shortcut field captured it and
///   swallows the chord so the frontmost app doesn't also react. This is what
///   makes keys like the one left of 1 on ISO/Turkish keyboards work, where
///   macOS can report a different key code than Carbon hotkeys expect.
/// • **Carbon `RegisterEventHotKey`** as the fallback without that permission.
final class HotkeyManager {
    static let shared = HotkeyManager()

    private struct Spec {
        let keyCode: UInt32
        let modifiers: UInt32

        var chord: HotkeyChord {
            HotkeyChord(keyCode: UInt16(truncatingIfNeeded: keyCode),
                        modifiers: modifiers & HotkeyChord.supportedModifiers)
        }
    }

    private static let signature: OSType = 0x52505253       /* "RPRS" */
    private static let probeSignature: OSType = 0x52505250  /* "RPRP" */

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var specs: [UInt32: Spec] = [:]
    /// Key code → when a press of it interrupted playback. The hotkey
    /// notification for that same press must not start another action.
    /// Time-limited because with combos the matching release may never be
    /// reported (a plain K interrupting playback is not the ⌃⌥K chord), which
    /// would otherwise swallow the next real press.
    private var suppressedKeys: [UInt32: CFAbsoluteTime] = [:]
    private static let suppressionWindow: CFAbsoluteTime = 1.0
    private var interruptingModifiers: Set<UInt16> = []
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?
    /// While > 0 (a shortcut field is capturing), no hotkey fires, so the
    /// press reaches the field instead.
    private var suspendCount = 0

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    /// False when only a listen-only tap could be created (it detects chords
    /// but cannot stop the frontmost app from also receiving them).
    private var tapSwallows = false
    /// Keys whose hotkey press the tap swallowed; their release is swallowed too.
    private var swallowedKeys: Set<UInt16> = []

    /// True when hotkeys are matched by the event tap rather than Carbon.
    var usesEventTap: Bool { tap != nil }
    var isSuspended: Bool { suspendCount > 0 }

    /// Called on the main queue with the chord of every hotkey that fires.
    /// Set only while the shortcut test window is open.
    var onFire: ((HotkeyChord) -> Void)?

    /// Which mechanism is delivering hotkeys right now, for the test window.
    var engineDescription: String {
        if suspendCount > 0 { return "Paused — a shortcut field is listening" }
        if tap != nil {
            return tapSwallows ? "Event tap (exact key codes)"
                               : "Event tap, listen-only (the app in front also gets the keys)"
        }
        return "Carbon fallback — grant Accessibility for exact key matching"
    }

    private init() {
        installHandler()
    }

    // MARK: - Registration

    /// Registers a global hotkey. Returns nil when Carbon refuses the chord
    /// (only detectable while Carbon is the active mechanism).
    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32 = 0, handler: @escaping () -> Void) -> UInt32? {
        let id = nextID
        nextID += 1
        let spec = Spec(keyCode: keyCode, modifiers: modifiers)
        if carbonActive {
            guard let ref = registerRef(id: id, spec: spec) else { return nil }
            refs[id] = ref
        }
        handlers[id] = handler
        specs[id] = spec
        return id
    }

    func unregister(_ id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers.removeValue(forKey: id)
        if let spec = specs.removeValue(forKey: id) { suppressedKeys.removeValue(forKey: spec.keyCode) }
    }

    func unregisterAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        handlers.removeAll()
        specs.removeAll()
        suppressedKeys.removeAll()
        interruptingModifiers.removeAll()
    }

    var registeredKeyCodes: Set<UInt16> {
        Set(specs.values.compactMap { UInt16(exactly: $0.keyCode) })
    }

    // MARK: - Mechanism

    /// Switch between the event tap (`true`) and Carbon (`false`). Call when
    /// Accessibility permission changes. Falls back to Carbon if the tap
    /// cannot be created.
    func setEventTapEnabled(_ enabled: Bool) {
        if enabled, tap == nil {
            installTap()
        } else if !enabled, tap != nil {
            removeTap()
        }
        syncCarbonRegistrations()
    }

    /// Temporarily silence every hotkey so a shortcut field can capture any
    /// key press, including ones Reprise itself has registered.
    func suspendAll() {
        suspendCount += 1
        syncCarbonRegistrations()
    }

    func resumeAll() {
        guard suspendCount > 0 else { return }
        suspendCount -= 1
        syncCarbonRegistrations()
    }

    private var carbonActive: Bool { suspendCount == 0 && tap == nil }

    /// Carbon holds registrations exactly when it is the active mechanism.
    private func syncCarbonRegistrations() {
        if carbonActive {
            for (id, spec) in specs where refs[id] == nil {
                if let ref = registerRef(id: id, spec: spec) { refs[id] = ref }
            }
        } else {
            for ref in refs.values { UnregisterEventHotKey(ref) }
            refs.removeAll()
        }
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

    // MARK: - Conflict checks

    /// Best-effort check that no other app holds this chord exclusively via
    /// Carbon. Call while hotkeys are suspended so Reprise's own don't count.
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

    /// Whether an enabled macOS keyboard shortcut (System Settings → Keyboard
    /// → Keyboard Shortcuts) uses this chord. The system acts on those first.
    static func isSystemShortcut(keyCode: UInt32, modifiers: UInt32) -> Bool {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr,
              let array = unmanaged?.takeRetainedValue(),
              let entries = (array as NSArray) as? [[String: Any]] else { return false }
        let wanted = modifiers & HotkeyChord.supportedModifiers
        return entries.contains { entry in
            // The CFSTR key constants are not imported into Swift; use their values.
            guard (entry["kHISymbolicHotKeyEnabled"] as? Bool) == true,
                  let code = (entry["kHISymbolicHotKeyCode"] as? NSNumber)?.uint32Value,
                  let mods = (entry["kHISymbolicHotKeyModifiers"] as? NSNumber)?.uint32Value else { return false }
            return code == keyCode && (mods & HotkeyChord.supportedModifiers) == wanted
        }
    }

    // MARK: - Playback interplay

    /// The same physical press that interrupted playback must not subsequently
    /// start another macro when its hotkey notification arrives.
    func suppressUntilRelease(keyCode: UInt32) {
        if specs.values.contains(where: { $0.keyCode == keyCode }) {
            suppressedKeys[keyCode] = CFAbsoluteTimeGetCurrent()
        }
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

    /// True (once) if `key` interrupted playback within the suppression window.
    private func consumeSuppression(of key: UInt32) -> Bool {
        guard let since = suppressedKeys.removeValue(forKey: key) else { return false }
        return CFAbsoluteTimeGetCurrent() - since < Self.suppressionWindow
    }

    private func fire(_ id: UInt32, keyCode: UInt32) {
        guard !consumeSuppression(of: keyCode), !shouldSuppressControlAction else { return }
        if let onFire, let chord = specs[id]?.chord { onFire(chord) }
        handlers[id]?()
    }

    // MARK: - Carbon delivery

    private func installHandler() {
        var types = [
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
                guard status == noErr, hkID.signature == HotkeyManager.signature else { return noErr }
                let manager = HotkeyManager.shared
                guard manager.carbonActive, let key = manager.specs[hkID.id]?.keyCode else { return noErr }
                if GetEventKind(eventRef) == UInt32(kEventHotKeyReleased) {
                    manager.suppressedKeys.removeValue(forKey: key)
                } else {
                    manager.fire(hkID.id, keyCode: key)
                }
                return noErr
            },
            types.count, &types, nil, &eventHandler
        )
    }

    // MARK: - Event tap delivery

    private func installTap() {
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        func create(_ options: CGEventTapOptions) -> CFMachPort? {
            CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: options,
                eventsOfInterest: mask,
                callback: { _, type, event, _ in
                    HotkeyManager.shared.handleTap(type: type, event: event)
                },
                userInfo: nil
            )
        }
        // An active tap needs Accessibility; a listen-only one needs only
        // Input Monitoring. Prefer swallowing, but detecting beats Carbon.
        var swallows = true
        var created = create(.defaultTap)
        if created == nil {
            created = create(.listenOnly)
            swallows = false
        }
        guard let newTap = created,
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0) else {
            NSLog("Reprise: hotkey event tap unavailable; using Carbon hotkeys.")
            return
        }
        tap = newTap
        tapSwallows = swallows
        tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
    }

    private func removeTap() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        swallowedKeys.removeAll()
    }

    /// Runs on the main run loop for every key press system-wide, so it only
    /// compares against the registered chords and defers actions.
    private func handleTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        // Macro playback can type a chord; that must never trigger an action.
        guard suspendCount == 0, !SyntheticPlaybackInput.isPlaybackEvent(event) else { return pass }
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))

        switch type {
        case .keyDown:
            let chord = HotkeyChord(keyCode: keyCode, modifiers: HotkeyChord.carbonModifiers(from: event.flags))
            guard let id = specs.first(where: { $0.value.chord == chord })?.key else { return pass }
            swallowedKeys.insert(keyCode)
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                // Leave the tap callback quickly; app logic runs right after.
                DispatchQueue.main.async { [weak self] in self?.fire(id, keyCode: UInt32(keyCode)) }
            }
            return nil
        case .keyUp:
            return swallowedKeys.remove(keyCode) != nil ? nil : pass
        default:
            return pass
        }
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
