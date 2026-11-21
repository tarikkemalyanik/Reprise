import AppKit
import SwiftUI

/// "Shortcut Test": shows which hotkey engine is active, the permissions it
/// depends on, every assigned shortcut with its raw key code, what macOS
/// reports for each key press, and which shortcuts actually fire. Makes a
/// shortcut that "does nothing" diagnosable without a debugger.
final class HotkeyDiagnosticsModel: ObservableObject {
    struct Entry: Identifiable {
        let id = UUID()
        let label: String
        let binding: HotkeyBinding
    }

    @Published private(set) var engine = ""
    @Published private(set) var accessibility = false
    @Published private(set) var inputMonitoring = false
    @Published private(set) var shortcuts: [Entry] = []
    @Published private(set) var lastKey: String?
    @Published private(set) var lastKeyVerdict: String?
    @Published private(set) var lastFired: String?

    private weak var controller: MenuBarController?
    private var monitors: [Any] = []
    private var timer: Timer?

    init(controller: MenuBarController) {
        self.controller = controller
    }

    func start() {
        guard monitors.isEmpty else { return }
        refresh()
        // Global: presses in other apps. Local: presses while this window is in front.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            self?.record(event)
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            self?.record(event)
            return event
        }) {
            monitors.append(local)
        }
        HotkeyManager.shared.onFire = { [weak self] chord in
            guard let self else { return }
            let label = self.shortcuts.first { $0.binding.chord == chord }?.label ?? "a shortcut"
            let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
            self.lastFired = "\(label) fired at \(time)"
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        HotkeyManager.shared.onFire = nil
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard let controller else { return }
        controller.state.refreshPermissions()
        engine = HotkeyManager.shared.engineDescription
        accessibility = controller.state.accessibilityGranted
        inputMonitoring = controller.state.inputMonitoringGranted
        shortcuts = controller.shortcutBindings().map { Entry(label: $0.label, binding: $0.binding) }
    }

    private func record(_ event: NSEvent) {
        let modifiers = HotkeyChord.carbonModifiers(from: event.modifierFlags)
        let pressed = HotkeyBinding(keyCode: event.keyCode, modifiers: modifiers,
                                    characters: event.characters(byApplyingModifiers: []))
        lastKey = "\(pressed.name)  ·  key code \(event.keyCode), modifiers \(modifiers)"
        if let match = shortcuts.first(where: { $0.binding.conflicts(with: pressed) }) {
            lastKeyVerdict = "Matches \(match.label)."
        } else {
            lastKeyVerdict = "No shortcut uses this exact combination."
        }
    }

    var report: String {
        var lines = ["Reprise shortcut test",
                     "Engine: \(engine)",
                     "Accessibility: \(accessibility ? "granted" : "missing")",
                     "Input Monitoring: \(inputMonitoring ? "granted" : "missing")",
                     "Shortcuts:"]
        lines += shortcuts.map {
            "  \($0.binding.name) — \($0.label) (key code \($0.binding.keyCode), modifiers \($0.binding.modifiers))"
        }
        lines.append("Last key press: \(lastKey ?? "none") \(lastKeyVerdict ?? "")")
        lines.append("Last shortcut fired: \(lastFired ?? "none")")
        return lines.joined(separator: "\n")
    }

    func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }
}

final class HotkeyDiagnosticsWindowController: NSWindowController, NSWindowDelegate {
    /// Window sweeps before playback leave this panel alone, so a shortcut
    /// that starts a macro can still be observed here.
    static let identifier = NSUserInterfaceItemIdentifier("Reprise.ShortcutTest")
    private let model: HotkeyDiagnosticsModel

    init(controller: MenuBarController) {
        model = HotkeyDiagnosticsModel(controller: controller)
        let host = NSHostingController(rootView: HotkeyDiagnosticsView(model: model))
        let panel = NSPanel(contentViewController: host)
        panel.title = "Shortcut Test"
        panel.styleMask = [.titled, .closable, .utilityWindow]
        panel.identifier = Self.identifier
        panel.level = .floating
        panel.hidesOnDeactivate = false   // stay visible while testing in another app
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.delegate = self
        panel.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        model.start()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        model.stop()
    }
}

private struct HotkeyDiagnosticsView: View {
    @ObservedObject var model: HotkeyDiagnosticsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                BrandMark(size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shortcut Test").font(.system(size: 14, weight: .semibold))
                    Text("Switch to another app and press your shortcut. This window stays on top and shows what macOS reports.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            group("Status") {
                row("Hotkey engine", model.engine, ok: model.engine.hasPrefix("Event tap"))
                row("Accessibility", model.accessibility ? "Granted" : "Missing", ok: model.accessibility)
                row("Input Monitoring", model.inputMonitoring ? "Granted" : "Missing", ok: model.inputMonitoring)
            }

            group("Your shortcuts") {
                if model.shortcuts.isEmpty {
                    Text("No shortcuts assigned.").font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    ForEach(model.shortcuts) { entry in
                        HStack(spacing: 8) {
                            KeyCapView(text: entry.binding.name, size: .sm)
                            Text(entry.label).font(.system(size: 11.5)).lineLimit(1)
                            Spacer()
                            Text("key \(entry.binding.keyCode) · mods \(entry.binding.modifiers)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            group("Last key press") {
                Text(model.lastKey ?? "Press any key…")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                if let verdict = model.lastKeyVerdict {
                    Text(verdict).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }

            group("Last shortcut fired") {
                Text(model.lastFired ?? "None yet")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.lastFired == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Brand.sigGreen))
            }

            HStack {
                Text("Copy the report and paste it in a message if a shortcut still doesn't work.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Copy Report") { model.copyReport() }
            }
        }
        .padding(18)
        .frame(width: 460)
    }

    @ViewBuilder
    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) { content() }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func row(_ title: String, _ value: String, ok: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Brand.sigGreen : Brand.sigAmber)
                .font(.system(size: 11))
            Text(title).font(.system(size: 11.5))
            Spacer()
            Text(value)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}
