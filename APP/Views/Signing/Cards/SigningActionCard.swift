import SwiftUI

struct SigningActionCard: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let canSign: Bool
    let isRunning: Bool
    let accent: Color
    @Binding var autoInstall: Bool
    let onTap: () -> Void
    var externalPhase: GlassActionButton.Phase? = nil

    private var isEnabled: Bool {
        canSign || isRunning
    }

    var body: some SwiftUI.View {
        VStack(spacing: 8) {
            GlassActionButton(
                title: "sign_start".localized,
                pendingLabel: "sign_running".localized,
                successLabel: "download_completed".localized,
                action: nil,
                externalPhase: externalPhase,
                onTap: onTap,
                width: nil,
                height: 46,
                fontSize: 15,
                icon: "signature",
                tintColor: accent,
                waveColors: GlassActionButton.blueWave,
                sweep: .init(from: .center, colors: GlassActionButton.blueWave),
                droplet: false
            )
            .environment(themeManager)
            .disabled(!isEnabled)

            if !isRunning {
                autoInstallRow
                    .padding(.top, 2)
            }
        }
    }

    private var autoInstallRow: some SwiftUI.View {
        GlassCheckbox(
            label: "sign_auto_install".localized,
            checked: $autoInstall
        )
        .environment(themeManager)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .liquidGlassSurface(cornerRadius: AppCorner.r(12), clear: true, live: true, floating: false)
    }
}

private struct SigningPrimaryButtonBackground: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
    let enabled: Bool
    let accent: Color

    func body(content: Content) -> some View {
        if enabled {
            content.liquidGlassActionRounded(cornerRadius: AppCorner.r(16), tint: accent.opacity(0.7))
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                        .fill(themeManager.surfacePrimary.opacity(0.55))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                        .strokeBorder(themeManager.hairline(0.10), lineWidth: 0.5)
                )
        }
    }
}
