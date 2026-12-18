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

private struct LiquidLensModifier: ViewModifier {
    var cornerRadius: CGFloat
    var rim: CGFloat
    var strength: CGFloat
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { size = proxy.size }
                        .onChange(of: proxy.size) { _, new in size = new }
                }
            }
            .modifier(LensEffectIfSized(size: size, cornerRadius: cornerRadius, rim: rim, strength: strength))
    }
}

private struct LensEffectIfSized: ViewModifier {
    let size: CGSize
    let cornerRadius: CGFloat
    let rim: CGFloat
    let strength: CGFloat

    func body(content: Content) -> some View {
        if size.width > 1, size.height > 1 {
            content
                .distortionEffect(
                    ShaderLibrary.lensBulge(
                        .float2(Float(size.width), Float(size.height)),
                        .float(Float(cornerRadius)),
                        .float(Float(rim)),
                        .float(Float(strength))
                    ),
                    maxSampleOffset: CGSize(width: strength, height: strength)
                )
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func liquidLens(cornerRadius: CGFloat, rim: CGFloat = 28, strength: CGFloat = 12) -> some View {
        modifier(LiquidLensModifier(cornerRadius: cornerRadius, rim: rim, strength: strength))
    }
}

struct LiquidLensGrid: View {
    var cols: Int = 13
    var rows: Int = 7
    var cell: CGFloat = 40
    var lineColor: Color = .primary.opacity(0.1)

    var body: some View {
        let width = CGFloat(cols) * cell
        let height = CGFloat(rows) * cell
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<cols, id: \.self) { col in
                        cell(col, row)
                    }
                }
            }
        }
        .frame(width: width, height: height)
    }

    private func fade(_ col: Int, _ row: Int) -> Double {
        let cx = (Double(cols) - 1) / 2
        let cy = (Double(rows) - 1) / 2
        let distance = hypot((Double(col) - cx) / (Double(cols) / 2), (Double(row) - cy) / (Double(rows) / 2))
        return min(1, max(0, (1 - distance) / 0.45))
    }

    private func cell(_ col: Int, _ row: Int) -> some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: cell, height: cell)
            .overlay(alignment: .topLeading) {
                VStack(spacing: 0) {
                    Rectangle().fill(lineColor).frame(height: 0.5)
                    HStack(spacing: 0) {
                        Rectangle().fill(lineColor).frame(width: 0.5)
                        Spacer(minLength: 0)
                    }
                }
            }
            .opacity(fade(col, row))
    }
}
