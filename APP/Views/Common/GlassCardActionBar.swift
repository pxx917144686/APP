import SwiftUI

struct GlassCardActionBar: View {
    let onHistory: (() -> Void)?
    let onGet: (() -> Void)?
    let onPurchase: (@MainActor () async -> Bool)?
    let isDownloading: Bool
    let isOwned: Bool?
    let title: String

    @Environment(ThemeManager.self) private var themeManager

    private var phase: GlassActionButton.Phase {
        if isDownloading { return .pending }
        if isOwned == true { return .success }
        return .idle
    }

    var body: some View {
        HStack(spacing: 6) {
            if let onHistory {
                Button(action: onHistory) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(themeManager.buttonSecondaryText)
                        .frame(width: 34, height: 32)
                        .liquidGlassActionCapsule(tint: themeManager.buttonSecondaryFill)
                }
                .buttonStyle(LiquidGlassPressStyle(swell: 1.03))
                .accessibilityLabel("testflight_history_builds".localized)
            }

            if let onGet {
                if let onPurchase {
                    GlassActionButton(
                        title: title,
                        pendingLabel: "purchasing".localized,
                        successLabel: "purchased".localized,
                        action: onPurchase,
                        externalPhase: isDownloading || isOwned == true ? phase : nil,
                        showsSuccess: false,
                        sweep: .init(from: .center, colors: GlassActionButton.greenWave)
                    )
                    .environment(themeManager)
                } else {
                    GlassActionButton(
                        title: title,
                        pendingLabel: "purchasing".localized,
                        successLabel: "purchased".localized,
                        action: nil,
                        externalPhase: phase,
                        onTap: onGet,
                        sweep: .init(from: .center, colors: GlassActionButton.greenWave)
                    )
                    .environment(themeManager)
                }
            }
        }
    }
}
