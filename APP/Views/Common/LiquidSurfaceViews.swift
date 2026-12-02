import SwiftUI
import UIKit
import simd

enum HDRSupport {
    static var isAPIAvailable: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    static var isDisplayCapable: Bool {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .compactMap(\.screen)
            .first
        return (screen?.potentialEDRHeadroom ?? 1) > 1.05
    }

    static var isAvailable: Bool { isAPIAvailable && isDisplayCapable }
}

enum HDRColor {
    static var strength: Double {
        let value = UserDefaults.standard.object(forKey: "APP.hdrStrength") == nil
            ? 0.8
            : UserDefaults.standard.double(forKey: "APP.hdrStrength")
        return min(max(value, 0), 1.6)
    }

    static var glowHeadroom: Double { 1 + strength }

    static var accentGlowHeadroom: Double { 1 + strength * 0.75 }

    static var accentFillHeadroom: Double { 1 + strength * 0.45 }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "APP.hdrColorEnabled") == nil
            ? true
            : UserDefaults.standard.bool(forKey: "APP.hdrColorEnabled")
    }

    static func boosted(_ color: Color, headroom: Double = glowHeadroom) -> Color {
        guard isEnabled, HDRSupport.isAPIAvailable else { return color }
        if #available(iOS 26.0, *) {
            return color.headroom(headroom)
        }
        return color
    }
}

extension Color {
    var hdrGlow: Color { HDRColor.boosted(self, headroom: HDRColor.accentGlowHeadroom) }
    var hdrAccent: Color { HDRColor.boosted(self, headroom: HDRColor.accentFillHeadroom) }
}

struct HDRImageHighlight: ViewModifier {
    let headroom: Double
    @Environment(\.isFastScrolling) private var isFastScrolling

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *), headroom > 1.01, HDRSupport.isAPIAvailable {
            content.colorEffect(
                ShaderLibrary.hdrHighlight(
                    .float(Float(headroom)),
                    .float(isFastScrolling ? 0 : 0.7)
                )
            )
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func hdrImageHighlight(headroom: Double, enabled: Bool = true) -> some View {
        if enabled {
            modifier(HDRImageHighlight(headroom: headroom))
        } else {
            self
        }
    }
}
