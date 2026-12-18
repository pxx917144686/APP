import SwiftUI

struct GlassCardActionBar: View {
    let onHistory: (() -> Void)?
    let onGet: (() -> Void)?
    let onPurchase: (@MainActor () async -> Bool)?
    let isDownloading: Bool
    let isOwned: Bool?
    let title: String

    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        HStack(spacing: 6) {
            if let onHistory {
                Button(action: onHistory) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(themeManager.capsuleForeground)
                        .frame(width: 34, height: 32)
                        .liquidGlassActionCapsule()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("testflight_history_builds".localized)
            }

            if let onGet {
                Group {
                    if isDownloading {
                        AppStoreProgressButtonStyle()
                    } else if isOwned == true {
                        Button(action: onGet) {
                            AppStoreOwnedButtonStyle()
                        }
                        .buttonStyle(.plain)
                    } else if let onPurchase {
                        GlassActionButton(
                            title: title,
                            pendingLabel: "purchasing".localized,
                            successLabel: "purchased".localized,
                            action: onPurchase
                        )
                        .environment(themeManager)
                    } else {
                        Button(action: onGet) {
                            Text(title)
                        }
                        .buttonStyle(AppStoreButtonStyle())
                    }
                }
            }
        }
    }
}
