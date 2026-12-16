import SwiftUI

struct SigningWizardStep<Content: SwiftUI.View>: SwiftUI.View {
    let title: String
    let status: String
    let isReady: Bool
    @SwiftUI.ViewBuilder var content: () -> Content

    @Environment(ThemeManager.self) private var themeManager

    init(
        title: String,
        status: String,
        isReady: Bool,
        @SwiftUI.ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.status = status
        self.isReady = isReady
        self.content = content
    }

    var body: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.app(size: 15, weight: .bold))
                    .foregroundStyle(themeManager.textPrimary)
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Image(systemName: isReady ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 9, weight: .bold))
                        .symbolSwapTransition()
                    Text(status)
                        .font(.app(size: 9.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(isReady ? themeManager.accentForeground : themeManager.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(isReady ? themeManager.accentColor.opacity(0.12) : themeManager.fillTertiary)
                )
            }

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
