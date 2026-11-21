import SwiftUI
import AppKit

/// The editor's readable view: one row per `MacroStep`. Selecting a step
/// selects its raw events, so the timeline highlights it and every sidebar
/// action (delete, shift, trim) works on steps too.
struct StepListView: View {
    let steps: [MacroStep]
    @Binding var selection: Set<Int>
    let onDelete: (MacroStep) -> Void

    private var actionCount: Int { steps.filter { $0.kind != .wait }.count }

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
                                StepRowView(step: step, selected: isSelected(step))
                                    .onTapGesture { select(step) }
                                    .contextMenu {
                                        if !step.indices.isEmpty {
                                            Button("Delete Step", role: .destructive) { onDelete(step) }
                                        }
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
    @State private var hovered = false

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
                if let detail = step.detail, step.kind != .type {
                    Text(detail)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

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
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
