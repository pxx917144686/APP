import SwiftUI

struct GlassGroupAction: Identifiable {
    let id: String
    let icon: String
    var reveal: String? = nil
    var alwaysRevealed: Bool = false
    var tint: Color? = nil
    var action: (() -> Void)? = nil

    init(id: String, icon: String, reveal: String? = nil, alwaysRevealed: Bool = false, tint: Color? = nil, action: (() -> Void)? = nil) {
        self.id = id
        self.icon = icon
        self.reveal = reveal
        self.alwaysRevealed = alwaysRevealed
        self.tint = tint
        self.action = action
    }
}

enum GlassGroupMaterial {
    case regular
    case clear
}

struct GlassButtonGroup: View {
    let actions: [GlassGroupAction]
    var material: GlassGroupMaterial = .regular
    var paneTint: Color? = nil
    var onAction: ((GlassGroupAction) -> Void)? = nil

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealedID: String?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                if index > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.12))
                        .frame(width: 0.5, height: 18)
                }
                item(action)
            }
        }
        .background {
            if let paneTint {
                Capsule().fill(paneTint.opacity(0.92))
            }
        }
        .liquidGlassSurface(cornerRadius: 20, clear: material == .clear, live: true, interactive: true, showsRim: true, floating: false)
        .clipShape(Capsule())
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: revealedID)
        .background {
            if revealedID != nil {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                            revealedID = nil
                        }
                    }
            }
        }
    }

    private func item(_ action: GlassGroupAction) -> some View {
        let revealed = revealedID == action.id || action.alwaysRevealed
        let word: String? = {
            if action.alwaysRevealed { return action.reveal }
            return revealedID == action.id ? action.reveal : nil
        }()
        return Button {
            if action.reveal != nil, revealedID != action.id, !action.alwaysRevealed {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                    revealedID = action.id
                }
                Haptics.soft()
            } else {
                onAction?(action)
                action.action?()
                if revealedID != nil {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                        revealedID = nil
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: action.icon)
                    .font(.system(size: 15, weight: .semibold))
                if let word {
                    Text(word)
                        .font(.app(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .scale(scale: 0.6, anchor: .leading).combined(with: .opacity)
                        )
                }
            }
            .foregroundStyle(foreground(for: action))
            .padding(.horizontal, revealed ? 14 : 11)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 1.06))
        .accessibilityLabel(action.reveal ?? action.id)
    }

    private func foreground(for action: GlassGroupAction) -> Color {
        if paneTint != nil { return .white }
        return action.tint ?? themeManager.textPrimary
    }
}

#Preview("GlassButtonGroup · 消息操作") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager

        var body: some View {
            ZStack {
                LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                    .liquidLens(cornerRadius: 28, rim: 30, strength: 14)

                HStack(spacing: 8) {
                    GlassButtonGroup(
                        actions: [GlassGroupAction(id: "back", icon: "arrow.left", reveal: "Back")],
                        paneTint: Color(hex: "#17181C")
                    )
                    GlassButtonGroup(actions: [
                        GlassGroupAction(id: "archive", icon: "archivebox", reveal: "Archive", alwaysRevealed: true),
                        GlassGroupAction(id: "report", icon: "flag", reveal: "Report", alwaysRevealed: true),
                    ])
                    GlassButtonGroup(
                        actions: [GlassGroupAction(id: "snooze", icon: "clock", reveal: "Snooze")],
                        material: .clear
                    )
                    GlassMenu(actions: [
                        GlassMenuAction(id: "read", label: "Mark as read", icon: "envelope.open"),
                        GlassMenuAction(id: "label", label: "Add label", icon: "tag"),
                        GlassMenuAction(id: "mute", label: "Mute thread", icon: "bell.slash"),
                        GlassMenuAction(id: "delete", label: "Delete", icon: "trash", destructive: true),
                    ])
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
