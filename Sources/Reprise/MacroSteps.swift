import AppKit
import Carbon.HIToolbox
import CoreGraphics

/// One human-readable action in a macro — "Click in Safari", "Type “hello”",
/// "Press ⌘C", "Wait 1.5 s" — backed by the raw events it was built from.
struct MacroStep: Identifiable, Equatable {
    enum Kind: Equatable {
        case click, doubleClick, rightClick, otherClick, drag, move, scroll
        case type, key, shortcut, modifiers, wait
    }

    var id: Int
    var kind: Kind
    var title: String
    var detail: String?
    /// Indices into the event list (empty for waits).
    var indices: [Int]
    var start: TimeInterval
    var end: TimeInterval

    var symbol: String {
        switch kind {
        case .click, .doubleClick: return "cursorarrow.click"
        case .rightClick, .otherClick: return "cursorarrow.click.2"
        case .drag: return "hand.draw"
        case .move: return "cursorarrow.motionlines"
        case .scroll: return "arrow.up.and.down"
        case .type: return "character.cursor.ibeam"
        case .key, .modifiers: return "keyboard"
        case .shortcut: return "command"
        case .wait: return "hourglass"
        }
    }
}

/// Groups raw events into `MacroStep`s.
struct MacroStepBuilder {
    /// Display name for a window anchor's app identifier.
    var appName: (String) -> String = { AppNames.displayName(for: $0) }
    /// The character a key types in the active layout: (keyCode, shift, option).
    var character: (UInt16, Bool, Bool) -> String? = { _, _, _ in nil }
    /// Gaps at least this long between steps become explicit wait steps.
    var waitThreshold: TimeInterval = 0.75

    /// The live builder: real app names and the user's keyboard layout.
    /// Create on the main thread (keyboard layout APIs require it).
    static func live() -> MacroStepBuilder {
        let translator = KeyTranslator()
        var builder = MacroStepBuilder()
        builder.character = { translator.character(for: $0, shift: $1, option: $2) }
        return builder
    }

    func steps(from events: [RecordedEvent]) -> [MacroStep] {
        var steps: [MacroStep] = []
        var pendingMoves: [Int] = []       // a run of pointer moves, emitted as its own step
        var pendingModifiers: [Int] = []   // modifier presses awaiting the next key/click
        var keyOwner: [UInt16: Int] = [:]  // keyCode → step that pressed it
        var lastClickPoint: CGPoint?

        func time(_ indices: [Int]) -> (TimeInterval, TimeInterval) {
            let times = indices.map { events[$0].time }
            return (times.min() ?? 0, times.max() ?? 0)
        }
        func append(_ kind: MacroStep.Kind, _ title: String, _ detail: String?, _ indices: [Int]) {
            let sorted = indices.sorted()
            let (start, end) = time(sorted)
            steps.append(MacroStep(id: 0, kind: kind, title: title, detail: detail,
                                   indices: sorted, start: start, end: end))
        }
        func extend(_ stepIndex: Int, with indices: [Int]) {
            guard steps.indices.contains(stepIndex) else { return }
            steps[stepIndex].indices = (steps[stepIndex].indices + indices).sorted()
            let (start, end) = time(steps[stepIndex].indices)
            steps[stepIndex].start = start
            steps[stepIndex].end = end
        }
        func flushMoves() {
            guard let last = pendingMoves.last else { return }
            append(.move, "Move pointer", "to \(format(events[last].location))", pendingMoves)
            pendingMoves.removeAll()
        }

        var i = 0
        while i < events.count {
            let e = events[i]
            switch e.kind {
            case .mouseMoved:
                pendingMoves.append(i)
                i += 1

            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                // The path to a click is its own "Move pointer" step, so it can
                // be deleted while the click stays (the cursor then jumps).
                flushMoves()
                let button = Self.button(e)
                var gesture = [i]
                var end = e.location
                var dragged = false
                var j = i + 1
                // (A `where` after several case patterns would guard only the
                // last one, so the button match is checked explicitly.)
                scan: while j < events.count {
                    let f = events[j]
                    switch f.kind {
                    case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                        guard Self.button(f) == button else { break scan }
                        gesture.append(j)
                        end = f.location
                        if hypot(f.x - e.x, f.y - e.y) >= 5 { dragged = true }
                    case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                        guard Self.button(f) == button else { break scan }
                        gesture.append(j)
                        end = f.location
                        j += 1
                        break scan
                    case .mouseMoved, .flagsChanged:
                        gesture.append(j)
                    default:
                        break scan
                    }
                    j += 1
                }
                let indices = pendingModifiers + gesture
                pendingModifiers.removeAll()
                let place = e.anchor.map { " in \(appName($0.app))" } ?? ""
                let mods = Self.modifierSymbols(e.flags)
                let prefix = mods.isEmpty ? "" : mods + " "

                if dragged {
                    append(.drag, "\(prefix)Drag\(place)", "\(format(e.location)) → \(format(end))", indices)
                    lastClickPoint = nil
                } else if e.kind == .leftMouseDown, e.clickCount >= 2,
                          let last = steps.indices.last,
                          steps[last].kind == .click || steps[last].kind == .doubleClick,
                          let point = lastClickPoint, hypot(point.x - e.x, point.y - e.y) < 5 {
                    // macOS reports a double-click as two clicks; the second has clickCount 2.
                    extend(last, with: indices)
                    steps[last].kind = .doubleClick
                    steps[last].title = "\(prefix)\(e.clickCount >= 3 ? "Triple" : "Double")-click\(place)"
                } else {
                    let (kind, name): (MacroStep.Kind, String) = {
                        switch e.kind {
                        case .rightMouseDown: return (.rightClick, "Right-click")
                        case .otherMouseDown: return (.otherClick, button == 2 ? "Middle-click" : "Button \(button + 1) click")
                        default: return (.click, "Click")
                        }
                    }()
                    append(kind, "\(prefix)\(name)\(place)", "at \(format(e.location))", indices)
                    lastClickPoint = e.location
                }
                i = j

            case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                // A drag without its mouse-down (e.g. trimmed) reads like a pointer path.
                pendingMoves.append(i)
                i += 1

            case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                if let last = steps.indices.last { extend(last, with: [i]) } else { pendingModifiers.append(i) }
                i += 1

            case .scrollWheel:
                flushMoves()
                var indices: [Int] = []
                var dy = 0, dx = 0
                var j = i
                while j < events.count, events[j].kind == .scrollWheel {
                    dy += Int(events[j].scrollDeltaY)
                    dx += Int(events[j].scrollDeltaX)
                    indices.append(j)
                    j += 1
                }
                let (title, amount): (String, Int) = dy != 0 || dx == 0
                    ? (dy >= 0 ? "Scroll up" : "Scroll down", abs(dy))
                    : (dx > 0 ? "Scroll left" : "Scroll right", abs(dx))
                append(.scroll, title, amount > 0 ? "\(amount) line\(amount == 1 ? "" : "s")" : nil,
                       pendingModifiers + indices)
                pendingModifiers.removeAll()
                i = j

            case .flagsChanged:
                // Releasing a modifier (⌘ after ⌘V) belongs to the key step it
                // finished, not to whatever comes next or a "modifier keys" row.
                if !Self.modifierIsDown(e), let last = steps.indices.last,
                   [.type, .key, .shortcut].contains(steps[last].kind),
                   !pendingModifiers.contains(where: { events[$0].keyCode == e.keyCode }) {
                    extend(last, with: [i])
                } else {
                    pendingModifiers.append(i)
                }
                i += 1

            case .keyDown:
                flushMoves()
                let flags = CGEventFlags(rawValue: e.flags)
                let carbon = HotkeyChord.carbonModifiers(from: flags)
                let command = flags.contains(.maskCommand) || flags.contains(.maskControl)
                let typed = command ? nil : character(e.keyCode, flags.contains(.maskShift), flags.contains(.maskAlternate))
                let indices = pendingModifiers + [i]
                pendingModifiers.removeAll()

                if let typed {
                    if let last = steps.indices.last, steps[last].kind == .type,
                       e.time - steps[last].end < 1.5 {
                        extend(last, with: indices)
                        let text = (steps[last].detail ?? "") + typed
                        steps[last].detail = text
                        steps[last].title = "Type “\(Self.ellipsized(text))”"
                    } else {
                        append(.type, "Type “\(Self.ellipsized(typed))”", typed, indices)
                    }
                } else {
                    let name = HotkeyBinding(keyCode: e.keyCode, modifiers: carbon,
                                             characters: character(e.keyCode, false, false)).name
                    let kind: MacroStep.Kind = command || carbon & HotkeyChord.carbonOption != 0 ? .shortcut : .key
                    let lastDetail = steps.last?.detail ?? ""
                    if let last = steps.indices.last, steps[last].kind == kind,
                       lastDetail == name || lastDetail.hasPrefix(name + " ×"),
                       e.time - steps[last].end < 1.0 {
                        // Repeated presses (arrow keys, Tab, autorepeat) collapse into one step.
                        let count = (Int(steps[last].detail?.split(separator: "×").last ?? "") ?? 1) + 1
                        extend(last, with: indices)
                        steps[last].detail = "\(name) ×\(count)"
                        steps[last].title = "Press \(name) ×\(count)"
                    } else {
                        append(kind, "Press \(name)", name, indices)
                    }
                }
                keyOwner[e.keyCode] = steps.count - 1
                i += 1

            case .keyUp:
                if let owner = keyOwner.removeValue(forKey: e.keyCode) {
                    extend(owner, with: [i])
                } else if let last = steps.indices.last {
                    extend(last, with: [i])
                } else {
                    pendingModifiers.append(i)
                }
                i += 1
            }
        }
        flushMoves()
        if !pendingModifiers.isEmpty {
            if let last = steps.indices.last {
                extend(last, with: pendingModifiers)
            } else {
                append(.modifiers, "Press modifier keys", nil, pendingModifiers)
            }
        }

        // Order by the first event each step owns, then insert waits.
        steps.sort { ($0.indices.first ?? 0) < ($1.indices.first ?? 0) }
        var result: [MacroStep] = []
        var previousEnd: TimeInterval = 0
        for step in steps {
            let gap = step.start - previousEnd
            if gap >= waitThreshold {
                result.append(MacroStep(id: 0, kind: .wait, title: "Wait",
                                        detail: String(format: "%.1f s", gap), indices: [],
                                        start: previousEnd, end: step.start))
            }
            result.append(step)
            previousEnd = max(previousEnd, step.end)
        }
        for index in result.indices { result[index].id = index }
        return result
    }

    private static func button(_ e: RecordedEvent) -> Int64 {
        switch e.kind {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged: return 0
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged: return 1
        default: return max(2, e.mouseButton)
        }
    }

    /// Whether a flagsChanged event presses (rather than releases) its key.
    private static func modifierIsDown(_ e: RecordedEvent) -> Bool {
        let flags = CGEventFlags(rawValue: e.flags)
        switch e.keyCode {
        case 54, 55: return flags.contains(.maskCommand)
        case 56, 60: return flags.contains(.maskShift)
        case 58, 61: return flags.contains(.maskAlternate)
        case 59, 62: return flags.contains(.maskControl)
        case 63: return flags.contains(.maskSecondaryFn)
        case 57: return flags.contains(.maskAlphaShift)
        default: return !flags.isEmpty
        }
    }

    private static func modifierSymbols(_ flags: UInt64) -> String {
        HotkeyChord(keyCode: 0, modifiers: HotkeyChord.carbonModifiers(from: CGEventFlags(rawValue: flags)))
            .modifierSymbols
    }

    private static func ellipsized(_ text: String, limit: Int = 32) -> String {
        let visible = text.replacingOccurrences(of: "\n", with: "↩")
        return visible.count > limit ? String(visible.prefix(limit)) + "…" : visible
    }

    private func format(_ p: CGPoint) -> String { "(\(Int(p.x.rounded())), \(Int(p.y.rounded())))" }
}

// MARK: - Keyboard layout

/// Translates key codes to characters with the active keyboard layout
/// (so a Turkish-Q layout reads “ı”, not the US “i”). Main thread only.
final class KeyTranslator {
    private let layoutData: Data?

    init() {
        if let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
           let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            layoutData = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        } else {
            layoutData = nil
        }
    }

    /// The printable character, or nil for control/function keys.
    func character(for keyCode: UInt16, shift: Bool, option: Bool) -> String? {
        guard let layoutData else { return nil }
        var modifiers: UInt32 = 0
        if shift { modifiers |= UInt32(shiftKey >> 8) & 0xFF }
        if option { modifiers |= UInt32(optionKey >> 8) & 0xFF }
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layoutData.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), modifiers,
                                  UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                  &deadKeyState, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: chars, count: length)
        guard let scalar = text.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar),
              !(0xF700...0xF8FF).contains(scalar.value) else { return nil }
        return text
    }
}

// MARK: - App names

enum AppNames {
    private static var cache: [String: String] = [:]

    /// "com.apple.Safari" → "Safari". Main thread only.
    static func displayName(for identifier: String) -> String {
        if let cached = cache[identifier] { return cached }
        var name = identifier.split(separator: ".").last.map(String.init) ?? identifier
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
            name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
        }
        cache[identifier] = name
        return name
    }
}
