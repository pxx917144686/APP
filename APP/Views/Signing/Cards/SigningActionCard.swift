import SwiftUI

struct SigningActionCard: SwiftUI.View {
    @EnvironmentObject private var themeManager: ThemeManager
    let canSign: Bool
    let isRunning: Bool
    let hint: String
    let accent: Color
    let onTap: () -> Void

    private var isEnabled: Bool {
        canSign || isRunning
    }

    private var fillStyle: AnyShapeStyle {
        if isEnabled {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [accent, Color.cyan.opacity(0.85)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        return AnyShapeStyle(themeManager.surfacePrimary)
    }

    var body: some SwiftUI.View {
        VStack(spacing: 6) {
            Button(action: onTap) {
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
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(isEnabled ? Color.white : themeManager.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background {
                    RoundedRectangle(cornerRadius: AppCorner.r(14), style: .continuous)
                        .fill(fillStyle)
                        .shadow(color: canSign ? accent.opacity(0.35) : .clear, radius: 10, y: 5)
                }
                .overlay {
                    if !isEnabled {
                        RoundedRectangle(cornerRadius: AppCorner.r(14), style: .continuous)
                            .strokeBorder(themeManager.hairline(0.10), lineWidth: 0.5)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isRunning)
            .opacity(isRunning ? 0.75 : 1)

            if !canSign && !isRunning {
                Text(hint)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
