import SwiftUI
import UIKit

extension Color {
    @MainActor
    static func adaptive(light: Color, dark: Color) -> Color {
        ThemeManager.shared.isDarkMode ? dark : light
    }

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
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
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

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
