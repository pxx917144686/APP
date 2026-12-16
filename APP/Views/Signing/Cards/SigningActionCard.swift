import SwiftUI

struct SigningActionCard: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let canSign: Bool
    let isRunning: Bool
    let hint: String
    let accent: Color
    @Binding var autoInstall: Bool
    let onTap: () -> Void

    private var isEnabled: Bool {
        canSign || isRunning
    }

    var body: some SwiftUI.View {
        VStack(spacing: 8) {
            Button {
                InteractionTiming.perform { onTap() }
            } label: {
                HStack(spacing: 8) {
                    if isRunning {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "signature")
                            .font(.system(size: 15, weight: .bold))
                    }
                    Text(isRunning ? "sign_running".localized : "sign_start".localized)
                        .font(.app(size: 15, weight: .bold))
                }
                .foregroundStyle(isEnabled ? Color.white : themeManager.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .modifier(SigningPrimaryButtonBackground(enabled: isEnabled, accent: accent))
            }
            .buttonStyle(PressScaleButtonStyle(scale: 0.97))
            .disabled(isRunning)
            .opacity(isRunning ? 0.75 : 1)

            if !canSign && !isRunning {
                Text(hint)
                    .font(.app(size: 9.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !isRunning {
                autoInstallRow
                    .padding(.top, 2)
            }
        }
    }

    private var autoInstallRow: some SwiftUI.View {
        Toggle(isOn: $autoInstall) {
            Text("sign_auto_install".localized)
                .font(.app(size: 11.5, weight: .medium))
                .foregroundStyle(themeManager.textPrimary)
        }
        .tint(accent)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .liquidGlassSurface(cornerRadius: AppCorner.r(12), clear: true, live: true)
    }
}


private struct SigningPrimaryButtonBackground: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
    let enabled: Bool
    let accent: Color

    func body(content: Content) -> some View {
        if enabled {
            content.liquidGlassActionRounded(cornerRadius: AppCorner.r(14), tint: accent.opacity(0.7))
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: AppCorner.r(14), style: .continuous)
                        .fill(themeManager.surfacePrimary.opacity(0.55))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppCorner.r(14), style: .continuous)
                        .strokeBorder(themeManager.hairline(0.10), lineWidth: 0.5)
                )
        }
    }
}
