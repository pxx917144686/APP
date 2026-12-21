import SwiftUI

enum MD3Shape {
    static let extraSmall: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let extraLarge: CGFloat = 28
    static let full: CGFloat = 999

    static func r(_ base: CGFloat) -> CGFloat {
        AppCorner.r(base)
    }
}

enum MD3TypeScale: CaseIterable {
    case displaySmall
    case headlineMedium
    case headlineSmall
    case titleLarge
    case titleMedium
    case titleSmall
    case bodyLarge
    case bodyMedium
    case bodySmall
    case labelLarge
    case labelMedium
    case labelSmall

    var size: CGFloat {
        switch self {
        case .displaySmall: return 34
        case .headlineMedium: return 26
        case .headlineSmall: return 22
        case .titleLarge: return 18
        case .titleMedium: return 16
        case .titleSmall: return 14
        case .bodyLarge: return 15
        case .bodyMedium: return 13
        case .bodySmall: return 12
        case .labelLarge: return 12
        case .labelMedium: return 11
        case .labelSmall: return 10
        }
    }

    var weight: Font.Weight {
        switch self {
        case .displaySmall, .headlineMedium, .headlineSmall, .titleLarge, .titleMedium:
            return .semibold
        case .titleSmall, .labelLarge, .labelMedium:
            return .medium
        default:
            return .regular
        }
    }

    @MainActor
    var font: Font {
        Font.app(size: size, weight: weight)
    }
}

extension Font {
    @MainActor
    static func md(_ role: MD3TypeScale) -> Font {
        role.font
    }
}

enum MD3Motion {
    static let shortDuration: TimeInterval = 0.15
    static let mediumDuration: TimeInterval = 0.25
    /// 与 AppMotion 词表对齐，避免两套参数漂移。
    static let standard = AppMotion.standard
    static let emphasized = AppMotion.gentle

    static func ease(_ duration: TimeInterval) -> Animation {
        .easeInOut(duration: duration)
    }
}

enum MD3StateLayer {
    static let hover: Double = 0.08
    static let focus: Double = 0.12
    static let pressed: Double = 0.12
}

extension ThemeManager {
    var surfaceContainerLowest: Color {
        adaptiveColor(
            light: Color.white,
            dark: Color(hex: "#0A141E")
        )
    }

    var surfaceContainerLow: Color {
        adaptiveColor(
            light: Color(hex: "#F7F9FB"),
            dark: AppPalette.darkCard
        )
    }

    var surfaceContainer: Color {
        adaptiveColor(
            light: AppPalette.lightSurfaceSecondary,
            dark: tonal(0.05)
        )
    }

    var surfaceContainerHigh: Color {
        adaptiveColor(
            light: Color(hex: "#EDF1F5"),
            dark: tonal(0.09)
        )
    }

    var surfaceContainerHighest: Color {
        adaptiveColor(
            light: AppPalette.lightBackground,
            dark: tonal(0.12)
        )
    }

    var primaryContainer: Color {
        isDarkMode
            ? blended(accentColor, with: .black, 0.62)
            : blended(accentColor, with: .white, 0.78)
    }

    var onPrimaryContainer: Color {
        isDarkMode
            ? blended(accentColor, with: .white, 0.55)
            : blended(accentColor, with: .black, 0.55)
    }

    var onPrimary: Color {
        accentForeground
    }

    var outline: Color { borderPrimary }

    var outlineVariant: Color { borderSecondary }

    var mdOnErrorContainer: Color {
        isDarkMode
            ? Color(hex: "#FFDAD6")
            : Color(hex: "#410E0B")
    }

    var mdErrorContainer: Color {
        isDarkMode
            ? Color(hex: "#8C1D18")
            : Color(hex: "#F9DEDC")
    }
}
