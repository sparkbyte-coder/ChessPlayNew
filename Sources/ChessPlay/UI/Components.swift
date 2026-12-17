import SwiftUI

// Small set of custom controls so the app has one consistent, modern look
// (and so everything renders in the offscreen self-test).

/// Icon button for toolbars: no chrome until hovered, soft rounded highlight.
struct ToolButtonStyle: ButtonStyle {
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        ToolButtonBody(configuration: configuration, destructive: destructive)
    }
}

private struct ToolButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let destructive: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(destructive && hovering && enabled ? Theme.accent : Color.primary.opacity(0.72))
            .frame(width: 34, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : (hovering && enabled ? 0.07 : 0)))
            )
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.28)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// A rounded container that groups related tool buttons.
struct ToolGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 2) { content }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06))
            )
    }
}

/// Capsule button: filled accent for the main action, soft grey otherwise.
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, prominent: prominent, compact: compact)
    }
}

private struct PillBody: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let compact: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : Color.primary.opacity(0.8))
            .padding(.horizontal, compact ? 12 : 18)
            .frame(height: compact ? 30 : 36)
            .background(
                Capsule(style: .continuous)
                    .fill(prominent
                          ? AnyShapeStyle(LinearGradient(colors: [Theme.accent.opacity(hovering ? 0.92 : 1), Color(hex: 0xA80D26)],
                                                         startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Color.primary.opacity(hovering ? 0.10 : 0.06)))
            )
            .shadow(color: prominent ? Theme.accent.opacity(0.28) : .clear, radius: 6, y: 2)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A selectable card used for choices (instead of segmented controls).
struct ChoiceTile<Content: View>: View {
    let selected: Bool
    var height: CGFloat = 86
    let action: () -> Void
    @ViewBuilder var content: Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected ? Theme.accent.opacity(0.075) : Color.primary.opacity(hovering ? 0.06 : 0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(selected ? Theme.accent : Color.primary.opacity(0.08), lineWidth: selected ? 1.75 : 1)
                )
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white, Theme.accent)
                            .padding(6)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}

/// Small uppercase section heading.
struct SectionLabel: View {
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
    }
}
