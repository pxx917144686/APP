import SwiftUI
import UIKit
import simd

private func shaderColor(_ color: Color) -> SIMD4<Float> {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 1
    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
    return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
}

private func vec4(_ color: Color) -> Shader.Argument {
    let c = shaderColor(color)
    return .float4(c.x, c.y, c.z, c.w)
}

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
        if headroom > 1.01 && HDRSupport.isAPIAvailable && !isFastScrolling {
            content.colorEffect(
                ShaderLibrary.hdrHighlight(
                    .float(Float(headroom)),
                    .float(0.7)
                )
            )
        } else {
            content
        }
    }
}

struct WaterEffectView: View {
    let accentColor: Color
    let paused: Bool
    @Environment(\.isFastScrolling) private var isFastScrolling

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused || isFastScrolling)) { timeline in
            GeometryReader { proxy in
                let time = paused ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                Rectangle()
                    .fill(Color.black)
                    .colorEffect(
                        ShaderLibrary.liquidWater(
                            .float2(proxy.size),
                            .float(time),
                            .float(1.0),
                            vec4(accentColor),
                            vec4(.cyan)
                        )
                    )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
