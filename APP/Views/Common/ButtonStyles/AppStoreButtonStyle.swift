import SwiftUI

struct AppStoreButtonStyle: ButtonStyle {
    @Environment(ThemeManager.self) var themeManager
    var width: CGFloat = 78

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(size: 13, weight: .semibold))
            .foregroundColor(themeManager.buttonPrimaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: width, height: 32)
            .liquidGlassActionCapsule(tint: themeManager.buttonPrimaryFill)
            .contentShape(Rectangle())
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.12, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct AppStoreProgressButtonStyle: View {
    @Environment(ThemeManager.self) var themeManager
    var width: CGFloat = 78

    var body: some View {
        HStack(spacing: 5) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: themeManager.capsuleForeground))
                .scaleEffect(0.6)
                .frame(width: 13, height: 13)

            Text("purchasing".localized)
                .font(.app(size: 12, weight: .semibold))
                .foregroundColor(themeManager.buttonPrimaryText)
                .lineLimit(1)
        }
        .frame(width: width, height: 32)
        .liquidGlassActionCapsule(tint: themeManager.buttonPrimaryFill.opacity(0.6))
        .contentShape(Rectangle())
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct AppStoreOwnedButtonStyle: View {
    @Environment(ThemeManager.self) private var themeManager
    var width: CGFloat = 78

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
            Text("purchased".localized)
                .font(.app(size: 12, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(themeManager.buttonSecondaryText)
        .frame(width: width, height: 32)
        .liquidGlassActionCapsule(tint: themeManager.buttonSecondaryFill)
        .contentShape(Rectangle())
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
