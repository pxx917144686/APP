import SwiftUI

struct GlassButton: View {
    enum GlassButtonSize { case sm, md, lg, xl }
    enum GlassButtonIconPosition { case start, end }

    let title: String
    var size: GlassButtonSize = .md
    var tint: Color? = nil
    var paneTint: Color? = nil
    var icon: String? = nil
    var iconPosition: GlassButtonIconPosition = .start
    var action: () -> Void = {}

    @Environment(ThemeManager.self) private var themeManager

    private var metrics: (height: CGFloat, hPadding: CGFloat, iconSize: CGFloat, fontSize: CGFloat) {
        switch size {
        case .sm: return (32, 14, 12, 13)
        case .md: return (40, 18, 14, 14)
        case .lg: return (48, 22, 16, 15)
        case .xl: return (56, 26, 18, 17)
        }
    }

    var body: some View {
        let m = metrics
        Button {
            Haptics.soft()
            action()
        } label: {
            HStack(spacing: 7) {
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
            .foregroundStyle(paneTint != nil ? .white : (tint ?? themeManager.accentForeground))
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
                    tint: themeManager.accentColor,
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
