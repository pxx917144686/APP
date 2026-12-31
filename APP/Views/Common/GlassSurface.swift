import SwiftUI
import UIKit

struct GlassSurface<Content: View>: View {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    var cornerRadius: CGFloat = 16
    var blur: CGFloat = 24
    var saturation: CGFloat = 1.8
    var tintOpacity: Double = 0.07
    var showsHighlight: Bool = true
    var recipe: GlassRecipeMaterial? = nil

    let content: Content

    init(
        cornerRadius: CGFloat = 16,
        blur: CGFloat = 24,
        saturation: CGFloat = 1.8,
        tintOpacity: Double = 0.07,
        showsHighlight: Bool = true,
        recipe: GlassRecipeMaterial? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.blur = blur
        self.saturation = saturation
        self.tintOpacity = tintOpacity
        self.showsHighlight = showsHighlight
        self.recipe = recipe
        self.content = content()
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var style: GlassStyle? { reduceTransparency ? nil : themeManager.glassStyle }

    private var skin: GlassSkin {
        style?.skin(dark: colorScheme == .dark) ?? .neutral(dark: colorScheme == .dark)
    }

    private var fillGradient: LinearGradient {
        LinearGradient(colors: [skin.fillTop, skin.fillBottom], startPoint: .top, endPoint: .bottom)
    }

    private var nativeTint: Color? {

        if style?.isClear == true, themeManager.presetCardOpacity == nil { return nil }
        guard themeManager.useCustomSurface || themeManager.useCustomBackground else { return themeManager.defaultSurfaceTint }
        return themeManager.surfacePrimary.opacity(themeManager.presetCardOpacity ?? skin.tintAlpha)
    }

    @available(iOS 26.0, *)
    private var nativeGlass: Glass {
        if let style, style != .frosted {
            return Glass.clear.tint(nativeTint)
        }
        let base = (style?.isClear == true || style == nil) && themeManager.presetCardOpacity == nil
            ? Glass.clear
            : Glass.regular
        return base.tint(nativeTint)
    }

    private var glossIntensity: Double { themeManager.glassIntensity }

    private var systemGlassActive: Bool {
        if #available(iOS 26.0, *), style?.usesSystemGlass != false { return true }
        return false
    }

    private var activeRecipe: GlassRecipeMaterial? {
        guard themeManager.liquidGlassEnabled, !reduceTransparency, !isFastScrolling,
              recipe != nil || showsHighlight else {
            return nil
        }
        if systemGlassActive { return recipe }
        if let recipe { return recipe }
        let clearStyle = style?.isClear == true || (style == nil && themeManager.presetCardOpacity == nil)
        return clearStyle ? .clear : .regular
    }

    var body: some View {
        Group {
            if !themeManager.liquidGlassEnabled {
                content
                    .background(themeManager.surfacePrimary, in: shape)
            } else if reduceTransparency {
                content
                    .background(themeManager.surfacePrimary, in: shape)
                    .overlay {
                        if showsHighlight {
                            GlassGlossOverlay(
                                shape: shape,
                                intensity: glossIntensity,
                                showsRim: true,
                                style: nil,
                                hdrHeadroom: themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
                            )
                        }
                    }
            } else if isFastScrolling {
                // Same first layer as the live branch, without the blur view — visually
                // near-identical over the static backdrop, and no flash on flip.
                content
                    .background {
                        ZStack {
                            shape.fill(fillGradient)
                            if let tint = themeManager.presetCardTint ?? themeManager.defaultSurfaceTint {
                                shape.fill(tint)
                            }
                        }
                    }
            } else if #available(iOS 26.0, *), style?.usesSystemGlass != false {
                content
                    .glassEffect(nativeGlass, in: shape)
            } else {
                content

                    .background {
                        ZStack {
                            shape.fill(fillGradient)
                            if let tint = themeManager.presetCardTint ?? themeManager.defaultSurfaceTint {
                                shape.fill(tint)
                            }
                        }
                    }
                    .background {
                        GlassBackdropViewRepresentable(
                            blur: skin.blur,
                            saturation: skin.saturation,
                            style: skin.material,
                            reduced: false
                        )
                        .clipShape(shape)
                    }
                    .overlay {
                        if showsHighlight, activeRecipe == nil {
                            GlassGlossOverlay(
                                shape: shape,
                                intensity: glossIntensity,
                                showsRim: true,
                                style: style,
                                hdrHeadroom: themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
                            )
                        }
                    }
                }
            }
        .glassRecipeEffect(
            activeRecipe,
            cornerRadius: cornerRadius,
            intensity: glossIntensity
        )
    }
}

struct GlassGlossOverlay<Shape: InsettableShape>: View {
    var shape: Shape
    var intensity: Double = 1
    var showsRim: Bool = true
    var style: GlassStyle? = nil
    var rimOnly: Bool = false
    var hdrHeadroom: Double? = nil

    @Environment(\.colorScheme) private var colorScheme

    private var skin: GlassSkin {
        style?.skin(dark: colorScheme == .dark) ?? .neutral(dark: colorScheme == .dark)
    }

    private var shadeColor: Color {
        colorScheme == .dark ? Color.black : Color(hex: "#24404F")
    }

    private func highlightWhite(_ opacity: Double) -> Color {
        let base = Color.white.opacity(opacity)
        guard let hdrHeadroom else { return base }
        return HDRColor.boosted(base, headroom: hdrHeadroom)
    }

    var body: some View {
        ZStack {
            if !rimOnly {
                bodyTint
                veil
                surfaceSheen
                cornerHighlight
                bottomRightShade
                bottomBounce
                if style == .glossy || style == nil || style == .clear || style == .shiny || style == .frosted {
                    specular
                }
                if style == .water || style == .clear {
                    innerGlow
                }
                grain
            }
            if showsRim {
                innerRim
                rim
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var bodyTint: some View {
        let dark = colorScheme == .dark
        let top = dark ? Color.white.opacity(0.045 * intensity) : Color.white.opacity(0.16 * intensity)
        let bottom = dark ? Color.black.opacity(0.14 * intensity) : Color(hex: "#24404F").opacity(0.08 * intensity)
        return shape.fill(
            LinearGradient(
                stops: [
                    .init(color: top, location: 0),
                    .init(color: Color.clear, location: 0.45),
                    .init(color: bottom, location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var bottomRightShade: some View {
        let dark = colorScheme == .dark
        let shade = dark ? Color.black.opacity(0.30 * intensity) : Color(hex: "#24404F").opacity(0.20 * intensity)
        return shape.fill(
            RadialGradient(
                stops: [
                    .init(color: shade, location: 0),
                    .init(color: shade.opacity(0.35), location: 0.42),
                    .init(color: Color.clear, location: 0.78)
                ],
                center: UnitPoint(x: 0.96, y: 0.96),
                startRadius: 0,
                endRadius: 300
            )
        )
    }

    private var grain: some View {
        let dark = colorScheme == .dark
        return shape.fill(
            ImagePaint(
                image: Image(uiImage: GlassGrainCache.shared.image(dark: dark)),
                scale: 1
            )
        )
        .opacity(GlassGrainCache.opacity(dark: dark) * intensity)
    }

    private var cornerHighlight: some View {
        let spec = colorScheme == .dark ? skin.specular : max(skin.specular, 0.16)
        return shape.fill(
            RadialGradient(
                stops: [
                    .init(color: highlightWhite(spec * 2.8 * intensity), location: 0),
                    .init(color: highlightWhite(spec * 1.1 * intensity), location: 0.26),
                    .init(color: Color.clear, location: 0.60)
                ],
                center: UnitPoint(x: 0.04, y: 0.02),
                startRadius: 0,
                endRadius: 320
            )
        )
        .blendMode(.plusLighter)
    }

    private var bottomBounce: some View {
        shape.fill(
            LinearGradient(
                stops: [
                    .init(color: Color.clear, location: 0.70),
                    .init(color: Color.white.opacity(0.03 * intensity), location: 0.92),
                    .init(color: Color.white.opacity(0.09 * intensity), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .blendMode(.plusLighter)
    }

    @ViewBuilder
    private var veil: some View {
        if style == .clear {
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.clear, location: 0.22),
                        .init(color: (colorScheme == .dark ? Color(hex: "#06131C") : Color(hex: "#4E7488"))
                            .opacity((colorScheme == .dark ? 0.22 : 0.04) * intensity), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private var surfaceSheen: some View {
        shape.fill(
            LinearGradient(
                stops: [
                    .init(color: highlightWhite(skin.sheen * intensity), location: 0),
                    .init(color: highlightWhite(skin.sheen * 0.34 * intensity), location: 0.16),
                    .init(color: Color.clear, location: 0.40),
                    .init(color: Color.clear, location: 0.55),
                    .init(color: colorScheme == .dark ? shadeColor.opacity(skin.shade * intensity) : Color.clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var specular: some View {
        shape.fill(
            LinearGradient(
                stops: [
                    .init(color: highlightWhite(skin.specular * intensity), location: 0),
                    .init(color: highlightWhite(skin.specular * 0.20 * intensity), location: 0.24),
                    .init(color: Color.clear, location: 0.54)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var innerRim: some View {
        shape.inset(by: 1.1).strokeBorder(
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(min(0.92, skin.rimTop * 0.9) * intensity), location: 0),
                    .init(color: Color.white.opacity(skin.rimMid * 0.7 * intensity), location: 0.38),
                    .init(color: Color.clear, location: 0.64)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: 1.2
        )
    }

    private var innerGlow: some View {
        shape.strokeBorder(
            LinearGradient(
                colors: [
                    Color.cyan.opacity(0.42 * intensity * skin.innerGlow),
                    Color.white.opacity(0.04),
                    Color.cyan.opacity(0.26 * intensity * skin.innerGlow)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: 1.2
        )
    }

    private var rim: some View {
        let dark = colorScheme == .dark
        let bottomEdge = dark
            ? Color.black.opacity(0.42 * intensity)
            : Color(hex: "#24404F").opacity(0.30 * intensity)
        let topEdge = dark
            ? Color.white.opacity(min(1, skin.rimTop * 1.15) * intensity)
            : Color.white.opacity(min(1, skin.rimTop * 1.4) * intensity)
        return shape.strokeBorder(
            LinearGradient(
                stops: [
                    .init(color: topEdge, location: 0),
                    .init(color: Color.white.opacity(skin.rimMid * intensity), location: 0.45),
                    .init(color: bottomEdge, location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: max(skin.rimWidth, 0.9)
        )
    }
}

final class GlassGrainCache {
    static let shared = GlassGrainCache()

    private let lock = NSLock()
    private var cachedDark: UIImage?
    private var cachedLight: UIImage?

    static func opacity(dark: Bool) -> Double { dark ? 0.085 : 0.055 }

    func image(dark: Bool) -> UIImage {
        lock.lock()
        let existing = dark ? cachedDark : cachedLight
        lock.unlock()
        if let existing { return existing }

        let made = render(dark: dark)
        lock.lock()
        if dark { cachedDark = made } else { cachedLight = made }
        lock.unlock()
        return made
    }

    private func render(dark: Bool) -> UIImage {
        let side = 96
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        var state: UInt32 = dark ? 0x9E37_79B9 : 0x85EB_CA6B
        func next() -> UInt32 {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return state
        }
        let next8 = { UInt8(truncatingIfNeeded: next()) }
        for i in 0..<(side * side) {
            let a = next8(), b = next8(), c = next8()
            let mean = (Int(a) + Int(b) + Int(c)) / 3
            let alpha = UInt8(max(0, min(255, 255 - abs(mean - 128) * 3)))
            pixels[i * 4] = 255
            pixels[i * 4 + 1] = 255
            pixels[i * 4 + 2] = 255
            pixels[i * 4 + 3] = alpha
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: side,
                height: side,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              )
        else {
            return UIImage()
        }
        return UIImage(cgImage: cg, scale: 1, orientation: .up)
    }
}

struct GlassBackdropViewRepresentable: UIViewRepresentable {
    var blur: CGFloat
    var saturation: CGFloat
    var style: UIBlurEffect.Style = .systemUltraThinMaterial
    var reduced: Bool = false

    func makeUIView(context: Context) -> GlassBackdropUIView {
        GlassBackdropUIView(blur: blur, saturation: saturation, style: style, reduced: reduced)
    }

    func updateUIView(_ uiView: GlassBackdropUIView, context: Context) {
        uiView.apply(blur: blur, saturation: saturation, style: style, reduced: reduced)
    }
}

final class GlassBackdropUIView: UIVisualEffectView {
    private static var effectCache: [UIBlurEffect.Style: UIBlurEffect] = [:]
    private static let effectLock = NSLock()

    private static func effect(for style: UIBlurEffect.Style) -> UIBlurEffect {
        effectLock.lock()
        defer { effectLock.unlock() }
        if let cached = effectCache[style] { return cached }
        let made = UIBlurEffect(style: style)
        effectCache[style] = made
        return made
    }

    private var blur: CGFloat
    private var saturation: CGFloat
    private var effectStyle: UIBlurEffect.Style
    private var reduced: Bool

    init(blur: CGFloat, saturation: CGFloat, style: UIBlurEffect.Style = .systemUltraThinMaterial, reduced: Bool = false) {
        self.blur = blur
        self.saturation = saturation
        self.effectStyle = style
        self.reduced = reduced
        super.init(effect: reduced ? nil : Self.effect(for: style))
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.allowsGroupOpacity = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(blur: CGFloat, saturation: CGFloat, style: UIBlurEffect.Style, reduced: Bool) {
        if effectStyle != style || self.reduced != reduced {
            effectStyle = style
            self.reduced = reduced
            effect = reduced ? nil : Self.effect(for: style)
        }
        self.blur = blur
        self.saturation = saturation
    }
}

struct ThemedGlassCardModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let cornerRadius: CGFloat
    var shadow: Bool = true

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var style: GlassStyle? { reduceTransparency ? nil : themeManager.glassStyle }

    private var skin: GlassSkin {
        style?.skin(dark: colorScheme == .dark) ?? .neutral(dark: colorScheme == .dark)
    }

    private var fillGradient: LinearGradient {
        LinearGradient(colors: [skin.fillTop, skin.fillBottom], startPoint: .top, endPoint: .bottom)
    }

    private var shadowColor: Color {
        colorScheme == .dark ? Color.black : Color(hex: "#0E2839")
    }

    private var presetBackdrop: ThemeBackdrop? {
        themeManager.activePreset?.backdrop(isDark: colorScheme == .dark)
    }

    private var nativeTint: Color? {

        if style?.isClear == true, themeManager.presetCardOpacity == nil { return nil }
        guard themeManager.useCustomSurface || themeManager.useCustomBackground else { return themeManager.defaultSurfaceTint }
        return themeManager.surfacePrimary.opacity(themeManager.presetCardOpacity ?? skin.tintAlpha)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if reduceTransparency {
            shape.fill(themeManager.surfacePrimary)
        } else if #available(iOS 26.0, *), style?.usesSystemGlass != false {
            let base: Glass = (style?.usesSystemBase ?? true)
                ? ((style?.isClear == true || style == nil) && themeManager.presetCardOpacity == nil ? Glass.clear : Glass.regular)
                : Glass.clear
            shape
                .fill(Color.clear)
                .glassEffect(base.tint(nativeTint), in: shape)
        } else {
            ZStack {

                GlassBackdropViewRepresentable(
                    blur: skin.blur,
                    saturation: skin.saturation,
                    style: skin.material,
                    reduced: false
                )
                shape.fill(fillGradient)
                if let tint = themeManager.presetCardTint ?? themeManager.defaultSurfaceTint {
                    shape.fill(tint)
                }
            }
            .clipShape(shape)
        }
    }

    func body(content: Content) -> some View {
        if !themeManager.liquidGlassEnabled {
            content
                .background { shape.fill(themeManager.surfacePrimary) }
                .overlay {
                    if themeManager.useCustomBorder {
                        shape.strokeBorder(themeManager.borderPrimary.opacity(0.4), lineWidth: 0.6)
                    }
                }
        } else {
            content
                .background(cardBackground)
                .overlay {
                    GlassGlossOverlay(
                        shape: shape,
                        intensity: min(1.3, themeManager.glassIntensity * 1.2),
                        showsRim: true,
                        style: style,
                        hdrHeadroom: themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
                    )
                }
                .overlay {
                    if themeManager.useCustomBorder, presetBackdrop != nil || style == nil {
                        shape.strokeBorder(
                            themeManager.borderPrimary.opacity(presetBackdrop != nil ? 0.55 : 0.55 * themeManager.glassIntensity),
                            lineWidth: presetBackdrop != nil ? 0.8 : 0.6
                        )
                    }
                }
                .background {
                    if shadow {
                        let intensity = themeManager.glassIntensity
                        let light = colorScheme != .dark
                        CachedShadowBackground(
                            cornerRadius: cornerRadius,
                            blur: (light ? 46 : skin.shadowRadius * 2.0) * intensity,
                            offsetX: 0,
                            offsetY: 0,
                            color: shadowColor,
                            opacity: min(1, (light ? 0.16 : skin.shadowOpacity * 0.9) * intensity)
                        )
                        CachedShadowBackground(
                            cornerRadius: cornerRadius,
                            blur: (light ? 32 : skin.shadowRadius * 1.4) * intensity,
                            offsetX: (light ? 3 : skin.shadowY * 0.35) * intensity,
                            offsetY: (light ? 16 : skin.shadowY * 1.8) * intensity,
                            color: shadowColor,
                            opacity: min(1, (light ? 0.24 : skin.shadowOpacity * 1.35) * intensity)
                        )
                    }
                }
        }
    }
}

extension View {
    func themedGlassCard(cornerRadius: CGFloat, shadow: Bool = true) -> some View {
        modifier(ThemedGlassCardModifier(cornerRadius: cornerRadius, shadow: shadow))
    }
}
