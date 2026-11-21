import Cocoa
import SwiftUI

extension HotkeyChord {
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        // The device-independent NSEvent bits share CGEventFlags' raw values.
        carbonModifiers(from: CGEventFlags(
            rawValue: UInt64(flags.intersection(.deviceIndependentFlagsMask).rawValue)
        ))
    }
}

/// Owns the keyboard while a shortcut field is listening. Reprise's own
/// Carbon hotkeys are suspended for the duration, otherwise pressing an
/// already-assigned chord would fire its action instead of reaching the field.
///
/// Capture must always end, or every hotkey stays disabled. So only one field
/// listens at a time, and listening stops when its window closes or loses
/// focus (a closed popover, a dismissed sheet) or when Reprise deactivates.
final class ShortcutCaptureSession: ObservableObject {
    @Published private(set) var isCapturing = false
    /// Modifiers currently held, for a live "⌃⌥…" preview.
    @Published private(set) var liveModifiers: UInt32 = 0

    private static weak var active: ShortcutCaptureSession?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var onKeyDown: ((NSEvent) -> Void)?

    func start(onKeyDown: @escaping (NSEvent) -> Void) {
        guard !isCapturing else { return }
        Self.active?.stop()
        Self.active = self
        HotkeyManager.shared.suspendAll()
        self.onKeyDown = onKeyDown
        isCapturing = true
        liveModifiers = 0

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification,
                                            object: nil, queue: .main) { [weak self] _ in self?.stop() })
        if let window = NSApp.keyWindow {
            for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.stop()
                })
            }
        }
        // Returning nil swallows the event, so menu key equivalents (⌘Q, ⌘W)
        // and the sheet's Esc/Return buttons do not act on the captured press.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self.isCapturing else { return event }
            if event.type == .flagsChanged {
                self.liveModifiers = HotkeyChord.carbonModifiers(from: event.modifierFlags)
            } else {
                self.onKeyDown?(event)
            }
            return nil
        }
    }

    func stop() {
        guard isCapturing else { return }
        tearDown()
        isCapturing = false
        liveModifiers = 0
    }

    private func tearDown() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        onKeyDown = nil
        if Self.active === self { Self.active = nil }
        HotkeyManager.shared.resumeAll()
    }

    deinit {
        if isCapturing { tearDown() }
    }
}

/// Click-to-record field for a global shortcut such as ⌃⌥1, ⌘⇧K or F5.
/// Esc cancels capture; an invalid or taken chord shows why and keeps listening.
struct ShortcutRecorderField: View {
    let binding: HotkeyBinding?
    var placeholder = "Record Shortcut"
    var allowsClear = false
    /// Begin listening as soon as the field appears.
    var autoStart = false
    /// Returns a message when the chord cannot be used. Runs while hotkeys
    /// are suspended, so availability probes see only other apps.
    let validate: (HotkeyBinding) -> String?
    let onChange: (HotkeyBinding?) -> Void

    @StateObject private var session = ShortcutCaptureSession()
    @State private var error: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button(action: toggleCapture) { fieldLabel }
                    .buttonStyle(.plain)
                    .help(session.isCapturing ? "Press the shortcut. Esc cancels." : "Click, then press a shortcut")
                    .accessibilityLabel(accessibilityText)

                if allowsClear, binding != nil, !session.isCapturing {
                    Button {
                        error = nil
                        onChange(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear shortcut")
                }
            }
            if let error {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 230, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { if autoStart { beginCapture() } }
        .onDisappear { session.stop() }
    }

    private var fieldLabel: some View {
        HStack(spacing: 6) {
            if session.isCapturing {
                Image(systemName: "keyboard")
                    .foregroundStyle(Color.accentColor)
                Text(session.liveModifiers == 0
                     ? "Type shortcut…"
                     : HotkeyChord(keyCode: 0, modifiers: session.liveModifiers).modifierSymbols + "…")
            } else if let binding {
                Text(binding.name)
            } else {
                Text(placeholder).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
        .lineLimit(1)
        .frame(minWidth: 104)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(session.isCapturing ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(session.isCapturing ? Color.accentColor : Color.primary.opacity(0.12),
                              lineWidth: session.isCapturing ? 1.4 : 0.5)
        )
        .contentShape(Rectangle())
    }

    private var accessibilityText: String {
        if session.isCapturing { return "Recording shortcut. Press keys, or Escape to cancel." }
        return binding.map { "Shortcut \($0.name). Click to change." } ?? "No shortcut. Click to record one."
    }

    private func toggleCapture() {
        if session.isCapturing {
            session.stop()
        } else {
            beginCapture()
        }
    }

    private func beginCapture() {
        error = nil
        session.start { event in handleKeyDown(event) }
    }

    private func handleKeyDown(_ event: NSEvent) {
        guard !event.isARepeat else { return }
        let modifiers = HotkeyChord.carbonModifiers(from: event.modifierFlags)
        if modifiers == 0, event.keyCode == 53 { // Esc
            session.stop()
            return
        }
        let candidate = HotkeyBinding(
            keyCode: event.keyCode,
            modifiers: modifiers,
            characters: event.characters(byApplyingModifiers: [])
        )
        if let message = validate(candidate) {
            error = message
            return
        }
        session.stop()
        error = nil
        onChange(candidate)
    }
}
