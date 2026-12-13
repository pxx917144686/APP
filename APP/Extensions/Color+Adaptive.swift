import SwiftUI
import UIKit
import os

private final class HexColorCache: @unchecked Sendable {
    private let storage = OSAllocatedUnfairLock<[String: Color]>(initialState: [:])

    func color(for key: String) -> Color? {
        storage.withLock { $0[key] }
    }

    func store(_ color: Color, for key: String) {
        storage.withLock { $0[key] = color }
    }
}

extension Color {
    private static let hexCache = HexColorCache()

    @MainActor
    static func adaptive(light: Color, dark: Color) -> Color {
        ThemeManager.shared.isDarkMode ? dark : light
    }

    init(hex: String) {
        let key = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let cached = Color.hexCache.color(for: key) {
            self = cached
            return
        }

        let hex = key.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 255)
        }
        let color = Color(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
        Color.hexCache.store(color, for: key)
        self = color
    }

    // Not `light:`/`dark:`: those labels collide with MarkdownUI's `init(light:dark:)`, making every call ambiguous.
    init(lightAppearance light: Color, darkAppearance dark: Color) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }

    static let orangeForeground = Color(lightAppearance: Color(hex: "#B45309"), darkAppearance: .orange)
    static let greenForeground = Color(lightAppearance: Color(hex: "#15803D"), darkAppearance: .green)
    static let redForeground = Color(lightAppearance: Color(hex: "#D02A22"), darkAppearance: .red)
    static let cyanForeground = Color(lightAppearance: Color(hex: "#0B7A9E"), darkAppearance: .cyan)

    var relativeLuminance: Double {
        let uic = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard uic.getRed(&r, green: &g, blue: &b, alpha: &a) else { return 0.5 }

        func linear(_ c: CGFloat) -> Double {
            c <= 0.04045 ? Double(c / 12.92) : pow((Double(c) + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    var isLight: Bool { relativeLuminance > 0.45 }

    func toHex() -> String {
        let uic = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1
        if uic.getRed(&r, green: &g, blue: &b, alpha: &a) {
            let red = lroundf(Float(r) * 255)
            let green = lroundf(Float(g) * 255)
            let blue = lroundf(Float(b) * 255)
            if a < 0.999 {
                return String(format: "#%02lX%02lX%02lX%02lX", red, green, blue, lroundf(Float(a) * 255))
            }
            return String(format: "#%02lX%02lX%02lX", red, green, blue)
        }
        guard let components = uic.cgColor.components, components.count >= 3 else {
            return "#000000"
        }
        let cr = Float(components[0])
        let cg = Float(components[1])
        let cb = Float(components[2])
        var ca = Float(1.0)
        if components.count >= 4 {
            ca = Float(components[3])
        }
        if ca != Float(1.0) {
            return String(format: "#%02lX%02lX%02lX%02lX", lroundf(cr * 255), lroundf(cg * 255), lroundf(cb * 255), lroundf(ca * 255))
        } else {
            return String(format: "#%02lX%02lX%02lX", lroundf(cr * 255), lroundf(cg * 255), lroundf(cb * 255))
        }
    }
}
