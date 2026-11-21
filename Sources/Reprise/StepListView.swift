import SwiftUI
import AppKit

/// The editor's readable view: one row per `MacroStep`. Selecting a step
/// selects its raw events, so the timeline highlights it and every sidebar
/// action (delete, shift, trim) works on steps too.
struct StepListView: View {
    let steps: [MacroStep]
    @Binding var selection: Set<Int>
    /// Deletes a step; for a wait, removes the pause itself.
    let onDelete: (MacroStep) -> Void
    /// Deletes every pointer move, so playback jumps straight to each click.
    let onRemoveAllMoves: () -> Void

    private var actionCount: Int { steps.filter { $0.kind != .wait }.count }
    private var moveCount: Int { steps.filter { $0.kind == .move }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("STEPS")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)
                Text("\(actionCount)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Spacer()
                if !selection.isEmpty {
                    Text("\(selection.count) event\(selection.count == 1 ? "" : "s") selected")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Brand.red500)
                }
                if moveCount > 0 {
                    Button(action: onRemoveAllMoves) {
                        Label("Remove pointer moves", systemImage: "cursorarrow.slash")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                    .help("Delete all \(moveCount) Move pointer steps; clicks stay and the pointer jumps to them")
                }
            }

            Group {
                if steps.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 22))
                            .foregroundStyle(.tertiary)
                        Text("No steps yet — record a macro to see it here.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(steps) { step in
                                StepRowView(step: step, selected: isSelected(step),
                                            onDelete: { onDelete(step) })
                                    .onTapGesture { select(step) }
                                    .contextMenu {
                                        Button(step.kind == .wait ? "Remove Wait" : "Delete Step",
                                               role: .destructive) { onDelete(step) }
                                    }
                            }
                        }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.03))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .padding(.top, 12)
    }

    private func isSelected(_ step: MacroStep) -> Bool {
        !step.indices.isEmpty && step.indices.allSatisfy(selection.contains)
    }

    private func select(_ step: MacroStep) {
        guard !step.indices.isEmpty else { return }
        let indices = Set(step.indices)
        let mods = NSApp.currentEvent?.modifierFlags ?? []
        if mods.contains(.command) || mods.contains(.shift) {
            if isSelected(step) { selection.subtract(indices) } else { selection.formUnion(indices) }
        } else {
            selection = indices
        }
    }
}

private struct StepRowView: View {
    let step: MacroStep
    let selected: Bool
    let onDelete: () -> Void
    @State private var hovered = false

    /// Typed text is in the title; a key step's detail only repeats its name.
    private var visibleDetail: String? {
        switch step.kind {
        case .type, .key, .shortcut: return nil
        default: return step.detail
        }
    }

    private var tint: Color {
        switch step.kind {
        case .click, .doubleClick: return Brand.sigGreen
        case .rightClick, .otherClick: return Brand.sigAmber
        case .drag: return Brand.sigViolet
        case .scroll: return Brand.sigTeal
        case .type, .key, .shortcut, .modifiers: return Brand.sigBlue
        case .move: return Color.secondary
        case .wait: return Color.secondary
        }
    }

    var body: some View {
        let isWait = step.kind == .wait
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tint.opacity(isWait ? 0.08 : 0.14))
                Image(systemName: step.symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(step.title)
                    .font(.system(size: 12, weight: selected ? .semibold : (isWait ? .regular : .medium)))
                    .foregroundStyle(isWait ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                if let detail = visibleDetail {
                    Text(detail)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hovered {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(isWait ? "Remove this wait" : "Delete this step")
                .accessibilityLabel(isWait ? "Remove wait" : "Delete \(step.title)")
            }

            if !isWait {
                Text(String(format: "%.2fs", step.start))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isWait ? 4 : 7)
        .background(
            ZStack(alignment: .leading) {
                Rectangle().fill(
                    selected ? Brand.red500.opacity(0.12)
                             : (hovered && !isWait ? Color.primary.opacity(0.035) : Color.clear))
                if selected {
                    Rectangle().fill(Brand.red500).frame(width: 2)
                }
            }
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: isWait ? "Remove wait" : "Delete step") { onDelete() }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
