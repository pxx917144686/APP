import SwiftUI

struct GlassButton: View {
    enum GlassButtonSize { case sm, md, lg, xl }
    enum GlassButtonIconPosition { case start, end }

    let title: String
    var size: GlassButtonSize = .md
    var tint: Double? = nil
    var paneTint: Color? = nil
    var icon: String? = nil
    var iconPosition: GlassButtonIconPosition = .end
    var action: () -> Void = {}

    @Environment(ThemeManager.self) private var themeManager

    private var metrics: (height: CGFloat, hPadding: CGFloat, iconSize: CGFloat, fontSize: CGFloat) {
        switch size {
        case .sm: return (32, 16, 14, 13)
        case .md: return (40, 20, 16, 14)
        case .lg: return (48, 24, 18, 15)
        case .xl: return (64, 32, 20, 18)
        }
    }

    private var spacing: CGFloat {
        switch size {
        case .sm: return 6
        case .md, .lg: return 8
        case .xl: return 10
        }
    }

    var body: some View {
        let m = metrics
        Button {
            Haptics.soft()
            action()
        } label: {
            HStack(spacing: spacing) {
                if let icon, iconPosition == .start {
                    Image(systemName: icon)
                        .font(.system(size: m.iconSize, weight: .semibold))
                }
                Text(title)
                    .font(.app(size: m.fontSize, weight: .semibold))
                    .lineLimit(1)
                if let icon, iconPosition == .end {
                    Image(systemName: icon)
                        .font(.system(size: m.iconSize, weight: .semibold))
                }
            }
            .foregroundStyle(paneTint != nil ? Color.white : themeManager.textPrimary)
            .padding(.horizontal, m.hPadding)
            .frame(height: m.height)
            .contentShape(Capsule())
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 1.03))
        .background {
            ZStack {
                if let paneTint {
                    Capsule().fill(paneTint.opacity(0.92))
                }
                GlassSurface(cornerRadius: m.height / 2, showsHighlight: true) {
                    Color.clear
                }
                if paneTint == nil, let tint {
                    Capsule().fill(
                        themeManager.surfacePrimary.opacity(min(max(tint, 0), 1))
                    )
                }
            }
        }
        .clipShape(Capsule())
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("GlassButton") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager

        var body: some View {
            ZStack {
                LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                    .liquidLens(cornerRadius: 28, rim: 30, strength: 14)

                GlassButton(
                    title: "Play",
                    size: .xl,
                    tint: 0,
                    icon: "play.fill",
                    iconPosition: .start,
                    action: {}
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
