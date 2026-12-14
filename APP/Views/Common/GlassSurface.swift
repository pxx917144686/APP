import SwiftUI
import UIKit

struct GlassSurface<Content: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    var cornerRadius: CGFloat = 16
    var blur: CGFloat = 24
    var saturation: CGFloat = 1.8
    var tintOpacity: Double = 0.07
    var showsHighlight: Bool = true

    let content: Content

    init(
        cornerRadius: CGFloat = 16,
        blur: CGFloat = 24,
        saturation: CGFloat = 1.8,
        tintOpacity: Double = 0.07,
        showsHighlight: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.blur = blur
        self.saturation = saturation
        self.tintOpacity = tintOpacity
        self.showsHighlight = showsHighlight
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
        let base = (style?.isClear == true || style == nil) && themeManager.presetCardOpacity == nil
            ? Glass.clear
            : Glass.regular
        return base.tint(nativeTint)
    }

    private var glossIntensity: Double { themeManager.glassIntensity }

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
            } else if #available(iOS 26.0, *) {
                content
                    .glassEffect(nativeGlass, in: shape)
                    .overlay {
                        if showsHighlight {
                            GlassGlossOverlay(
                                shape: shape,
                                intensity: glossIntensity,
                                showsRim: true,
                                style: style,
                                hdrHeadroom: themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
                            )
                        }
                    }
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
                        if showsHighlight {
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
    @Environment(\.isFastScrolling) private var isFastScrolling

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
                veil
                if !isFastScrolling {
                    surfaceSheen
                    if style == .glossy || style == nil {
                        specular
                    }
                    if style == .water {
                        innerGlow
                    }
                }
            }
            if showsRim {
                innerRim
                rim
            }
        }
        .drawingGroup(opaque: false, colorMode: .linear)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var veil: some View {
        if style == .clear {
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.clear, location: 0.18),
                        .init(color: (colorScheme == .dark ? Color(hex: "#06131C") : Color(hex: "#4E7488"))
                            .opacity((colorScheme == .dark ? 0.30 : 0.16) * intensity), location: 1)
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
                    .init(color: shadeColor.opacity(skin.shade * intensity), location: 1)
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
        shape.strokeBorder(
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(skin.rimTop * intensity), location: 0),
                    .init(color: Color.white.opacity(skin.rimMid * intensity), location: 0.48),
                    .init(color: Color.white.opacity(skin.rimBottom * intensity), location: 1)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: skin.rimWidth
        )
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
    private var blur: CGFloat
    private var saturation: CGFloat
    private var effectStyle: UIBlurEffect.Style
    private var reduced: Bool

    init(blur: CGFloat, saturation: CGFloat, style: UIBlurEffect.Style = .systemUltraThinMaterial, reduced: Bool = false) {
        self.blur = blur
        self.saturation = saturation
        self.effectStyle = style
        self.reduced = reduced
        super.init(effect: reduced ? nil : UIBlurEffect(style: style))
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(blur: CGFloat, saturation: CGFloat, style: UIBlurEffect.Style, reduced: Bool) {
        if effectStyle != style || self.reduced != reduced {
            effectStyle = style
            self.reduced = reduced
            effect = reduced ? nil : UIBlurEffect(style: style)
        }
        guard self.blur != blur || self.saturation != saturation else { return }
        self.blur = blur
        self.saturation = saturation
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        let backdrop = subviews.first { String(describing: type(of: $0)).contains("Backdrop") } ?? subviews.first
        guard let layer = backdrop?.layer,
              let filters = layer.value(forKey: "filters") as? [NSObject] else {
            return
        }

        for filter in filters {
            let name = (filter.value(forKey: "name") as? String) ?? String(describing: type(of: filter))
            if name.localizedCaseInsensitiveContains("gaussian") {
                filter.setValue(blur, forKey: "inputRadius")
            } else if name.localizedCaseInsensitiveContains("saturate") {
                filter.setValue(saturation, forKey: "inputAmount")
            }
        }
    }
}

struct ThemedGlassCardModifier: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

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
        } else if #available(iOS 26.0, *) {
            let base = (style?.isClear == true || style == nil) && themeManager.presetCardOpacity == nil
                ? Glass.clear
                : Glass.regular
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
                        intensity: themeManager.glassIntensity,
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
                .shadow(
                    color: shadowColor.opacity(shadow && !isFastScrolling ? skin.shadowOpacity * themeManager.glassIntensity : 0),
                    radius: shadow && !isFastScrolling ? skin.shadowRadius * themeManager.glassIntensity : 0,
                    x: 0,
                    y: shadow && !isFastScrolling ? skin.shadowY : 0
                )
        }
    }
}

extension View {
    func themedGlassCard(cornerRadius: CGFloat, shadow: Bool = true) -> some View {
        modifier(ThemedGlassCardModifier(cornerRadius: cornerRadius, shadow: shadow))
    }
}
