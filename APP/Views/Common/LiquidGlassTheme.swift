import SwiftUI
import UIKit

struct LiquidGlassBackdrop: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isFastScrolling) private var isFastScrolling

    var body: some View {
        ZStack {
            Rectangle()
                .fill(baseColor)

            if let style = themeManager.glassStyle {
                GlassBackdropLayer(style: style)
                    .environmentObject(themeManager)
            } else {
                ambientMesh
                ambientGlow
                grainTexture
                depthGradient
            }
        }
        .ignoresSafeArea()
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var isDark: Bool { colorScheme == .dark }
    private var hasGlassStyle: Bool { themeManager.glassStyle != nil }

    private var depthTopColor: Color {
        guard hasGlassStyle else { return Color.white.opacity(isDark ? 0.045 : 0.18) }
        return Color.white.opacity(isDark ? 0.05 : 0.22)
    }

    private var depthBottomColor: Color {
        guard hasGlassStyle else { return Color.black.opacity(isDark ? 0.28 : 0.045) }
        return (isDark ? Color.black : Color(hex: "#7E9AAB")).opacity(isDark ? 0.34 : 0.30)
    }

    private var shadeColor: Color {
        (isDark ? Color.black : Color(hex: "#5F7A8A")).opacity(isDark ? 0.42 : 0.14)
    }

    private var baseColor: Color {
        if themeManager.useCustomBackground { return themeManager.customBackgroundColor }
        return colorScheme == .dark ? Color(hex: "#06101A") : Color(hex: "#E4EEF5")
    }

    
    @ViewBuilder
    private var ambientMesh: some View {
        if #available(iOS 18.0, *) {
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    [0.00, 0.00], [0.50, 0.00], [1.00, 0.00],
                    [0.00, 0.46], [0.56, 0.52], [1.00, 0.44],
                    [0.00, 1.00], [0.48, 1.00], [1.00, 1.00]
                ],
                colors: ambientMeshColors
            )
            .blur(radius: 14)
            .opacity(isDark ? 0.9 : 0.8)
        } else {
            LinearGradient(colors: ambientMeshColors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var ambientMeshColors: [Color] {
        let accent = themeManager.accentColor
        if isDark {
            return [
                Color(hex: "#06121F"), accent.opacity(0.46), Color(hex: "#0D3350"),
                Color(hex: "#0A2036"), accent.opacity(0.30), Color(hex: "#176188"),
                Color(hex: "#030B14"), Color(hex: "#0C2E4A"), Color(hex: "#1B5C7C")
            ]
        }
        return [
            Color(hex: "#D6E9FA"), accent.opacity(0.44), Color(hex: "#BFDFF6"),
            Color(hex: "#D3EAFA"), Color(hex: "#F4FBFF"), Color(hex: "#AFD8F3"),
            Color(hex: "#DFF1FD"), Color(hex: "#C3E4F8"), Color(hex: "#EDF9FF")
        ]
    }

    
    private var ambientGlow: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Circle()
                    .fill(themeManager.accentColor.opacity(isDark ? 0.28 : 0.22))
                    .frame(width: w * 0.85, height: w * 0.85)
                    .blur(radius: 64)
                    .offset(x: -w * 0.22, y: -h * 0.18)
                Circle()
                    .fill(Color(hex: "#6EC8FF").opacity(isDark ? 0.20 : 0.18))
                    .frame(width: w * 0.7, height: w * 0.7)
                    .blur(radius: 58)
                    .offset(x: w * 0.30, y: h * 0.05)
                Circle()
                    .fill(Color(hex: "#B48CFF").opacity(isDark ? 0.17 : 0.14))
                    .frame(width: w * 0.6, height: w * 0.6)
                    .blur(radius: 58)
                    .offset(x: -w * 0.10, y: h * 0.35)
            }
        }
        .ignoresSafeArea()
    }

    
    private var grainTexture: some View {
        Canvas { context, size in
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func next() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat(seed >> 40) / CGFloat(1 << 24)
            }
            let step: CGFloat = 13
            var y: CGFloat = 0
            while y < size.height {
                var x: CGFloat = 0
                while x < size.width {
                    let v = next()
                    let rect = CGRect(x: x + v * 4, y: y + next() * 4, width: 1.1, height: 1.1)
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.10 + v * 0.22)))
                    x += step
                }
                y += step
            }
        }
        .blendMode(.softLight)
        .opacity(isDark ? 0.55 : 0.35)
        .allowsHitTesting(false)
    }

    private var depthGradient: some View {
        LinearGradient(
            stops: colorScheme == .dark
                ? [
                    .init(color: Color.white.opacity(0.045), location: 0),
                    .init(color: Color.clear, location: 0.30),
                    .init(color: Color.black.opacity(0.28), location: 1)
                ]
                : [
                    .init(color: Color.white.opacity(0.18), location: 0),
                    .init(color: Color.clear, location: 0.34),
                    .init(color: Color.black.opacity(0.045), location: 1)
                ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

struct GlassBackdropLayer: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    let style: GlassStyle

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let dark = colorScheme == .dark
            let strength = style.backdropOpacity(dark: dark)

            ZStack {
                depthWithLight(dark: dark)

                cloud(themeManager.accentColor, diameter: size.width * 1.05, opacity: strength)
                    .offset(x: -size.width * 0.34, y: -size.height * 0.20)

                cloud(Color.cyan, diameter: size.width * 0.86, opacity: strength * 0.55)
                    .offset(x: size.width * 0.40, y: size.height * 0.02)

                cloud(dark ? Color(hex: "#1E5E86") : Color(hex: "#A8CBE2"),
                      diameter: size.width * 0.78,
                      opacity: strength * 0.48)
                    .offset(x: size.width * 0.02, y: size.height * 0.55)

                bottomShade(dark: dark)
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func depthWithLight(dark: Bool) -> some View {
        let baseAlpha = dark ? 0.05 : 0.22
        let sheen = style.backdropSheen(dark: dark)
        let topAlpha = 1 - (1 - baseAlpha) * (1 - sheen)
        let midAlpha = sheen * (1 - 0.38 / 0.42)
        return LinearGradient(
            stops: [
                .init(color: Color.white.opacity(topAlpha), location: 0),
                .init(color: Color.white.opacity(midAlpha), location: 0.38),
                .init(color: Color.clear, location: 0.42),
                .init(color: (dark ? Color.black : Color(hex: "#7E9AAB")).opacity(dark ? 0.34 : 0.30), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func bottomShade(dark: Bool) -> some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        Color.clear,
                        (dark ? Color.black : Color(hex: "#5F7A8A")).opacity(dark ? 0.42 : 0.14)
                    ],
                    startPoint: UnitPoint(x: 0.5, y: 0.58),
                    endPoint: .bottom
                )
            )
    }

    private var hdrCloudColor: (Color) -> Color {
        { base in
            guard themeManager.hdrColorEnabled else { return base }
            return HDRColor.boosted(base, headroom: 1.5)
        }
    }

    private func cloud(_ color: Color, diameter: CGFloat, opacity: Double) -> some View {
        let tint = hdrCloudColor(color)
        return Circle()
            .fill(
                RadialGradient(
                    stops: [
                        .init(color: tint.opacity(opacity), location: 0),
                        .init(color: tint.opacity(opacity * 0.82), location: 0.36),
                        .init(color: tint.opacity(opacity * 0.42), location: 0.66),
                        .init(color: tint.opacity(opacity * 0.12), location: 0.88),
                        .init(color: tint.opacity(0), location: 1)
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter / 2
                )
            )
            .frame(width: diameter, height: diameter)
    }
}

struct LiquidGlassSurfaceModifier: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    let cornerRadius: CGFloat
    let clear: Bool
    var live: Bool = false
    var interactive: Bool = false
    var solid: Bool = false
    var showsRim: Bool = true
    var flat: Bool = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var glassStyle: GlassStyle? { reduceTransparency ? nil : themeManager.glassStyle }

    private var isGlassPreset: Bool { glassStyle != nil }

    private var hdrHeadroom: Double? {
        themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
    }

    private var skin: GlassSkin {
        glassStyle?.skin(dark: colorScheme == .dark) ?? .neutral(dark: colorScheme == .dark)
    }

    private var useClearGlass: Bool { glassStyle?.isClear == true || glassStyle == nil || clear }

    private var surfaceTint: Color? {
        
        if glassStyle?.isClear == true { return nil }
        guard themeManager.useCustomSurface || themeManager.useCustomBackground else { return nil }
        let alpha = isGlassPreset ? skin.tintAlpha : (colorScheme == .dark ? 0.55 : 0.72)
        return themeManager.surfacePrimary.opacity(alpha)
    }

    private var shadowColor: Color {
        colorScheme == .dark ? Color.black : Color(hex: "#0E2839")
    }

    private var fillGradient: LinearGradient {
        LinearGradient(colors: [skin.fillTop, skin.fillBottom], startPoint: .top, endPoint: .bottom)
    }

    private var fillColors: (top: Color, bottom: Color) {
        if themeManager.useCustomSurface || themeManager.useCustomBackground {
            let base = themeManager.surfacePrimary
            return (base.opacity(isGlassPreset ? 0.92 : 0.98), base.opacity(isGlassPreset ? 0.86 : 0.94))
        }
        return colorScheme == .dark
            ? (Color.white.opacity(0.075), Color.white.opacity(0.04))
            : (Color.white.opacity(0.46), Color.white.opacity(0.30))
    }

    private var staticFill: LinearGradient {
        LinearGradient(colors: [fillColors.top, fillColors.bottom], startPoint: .top, endPoint: .bottom)
    }

    private var shadeColor: Color {
        colorScheme == .dark ? Color.black : Color(hex: "#24404F")
    }

    @ViewBuilder
    private var themedBorder: some View {
        if showsRim && themeManager.useCustomBorder && !isGlassPreset {
            shape.strokeBorder(themeManager.borderPrimary.opacity(0.55), lineWidth: 0.6)
        }
    }

    @available(iOS 26.0, *)
    private func resolvedGlass() -> Glass {
        if let glassStyle {
            return glassStyle.nativeGlass(tint: surfaceTint, interactive: interactive)
        }
        return (useClearGlass ? Glass.clear : .regular)
            .tint(surfaceTint)
            .interactive(interactive)
    }

    private func solidSurface(_ content: Content) -> some View {
        content
            .background {
                shape
                    .fill(staticFill)
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity * 0.8),
                        radius: skin.shadowRadius,
                        x: 0,
                        y: skin.shadowY
                    )
            }
            .overlay {
                GlassGlossOverlay(
                    shape: shape,
                    showsRim: showsRim,
                    style: glassStyle,
                    hdrHeadroom: themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
                )
            }
            .overlay(themedBorder)
    }

    func body(content: Content) -> some View {
        Group {
            if flat {
                content
                    .background(themeManager.surfacePrimary, in: shape)
                    .overlay(themedBorder)
            } else if reduceTransparency {
                content
                    .background(themeManager.surfacePrimary, in: shape)
                    .overlay(themedBorder)
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity * 0.6),
                        radius: skin.shadowRadius,
                        x: 0,
                        y: skin.shadowY
                    )
            } else if solid {
                solidSurface(content)
            } else if #available(iOS 26.0, *) {
                content
                    .glassEffect(resolvedGlass(), in: shape)
                    .overlay {
                        if !flat {
                            GlassGlossOverlay(shape: shape, showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                        }
                    }
                    .overlay(themedBorder)
                    .shadow(
                        color: flat ? Color.clear : shadowColor.opacity(skin.shadowOpacity),
                        radius: flat ? 0 : skin.shadowRadius,
                        x: 0,
                        y: flat ? 0 : skin.shadowY
                    )
            } else if live {
                content
                    .background { shape.fill(fillGradient) }
                    .background {
                        GlassBackdropViewRepresentable(
                            blur: skin.blur,
                            saturation: skin.saturation,
                            style: skin.material
                        )
                        .clipShape(shape)
                    }
                    .overlay {
                        if !flat {
                            GlassGlossOverlay(shape: shape, showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                        }
                    }
                    .overlay(themedBorder)
                    .shadow(
                        color: flat ? Color.clear : shadowColor.opacity(skin.shadowOpacity),
                        radius: flat ? 0 : skin.shadowRadius,
                        x: 0,
                        y: flat ? 0 : skin.shadowY
                    )
            } else {
                solidSurface(content)
            }
        }
    }
}

extension View {
    func liquidGlassSurface(cornerRadius: CGFloat = 16, clear: Bool = false, live: Bool = false, interactive: Bool = false, solid: Bool = false, showsRim: Bool = true, flat: Bool = false) -> some View {
        modifier(LiquidGlassSurfaceModifier(cornerRadius: cornerRadius, clear: clear, live: live, interactive: interactive, solid: solid, showsRim: showsRim, flat: flat))
    }

    func liquidGlassCircle(clear: Bool = false, live: Bool = false, interactive: Bool = false, showsRim: Bool = true) -> some View {
        modifier(LiquidGlassCircleModifier(clear: clear, live: live, interactive: interactive, showsRim: showsRim))
    }

    
    func liquidGlassActionCapsule(tint: Color? = nil, interactive: Bool = true, showsRim: Bool = true) -> some View {
        modifier(LiquidGlassActionCapsuleModifier(tint: tint, interactive: interactive, showsRim: showsRim))
    }

    
    func glassListBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background {
                LiquidGlassBackdrop()
                    .ignoresSafeArea()
            }
    }

    @ViewBuilder
    func swipeActionsContainerIfAvailable() -> some View {
        if #available(iOS 27.0, *) {
            self.swipeActionsContainer()
        } else {
            self
        }
    }

    
    @ViewBuilder
    func glassScrollEdge(_ edges: Edge.Set = .top) -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            self
        }
    }

    
    @ViewBuilder
    func glassBackgroundExtension() -> some View {
        if #available(iOS 26.0, *) {
            self.backgroundExtensionEffect()
        } else {
            self
        }
    }

    
    func liquidGlassActionRounded(cornerRadius: CGFloat, tint: Color? = nil, interactive: Bool = true, showsRim: Bool = true) -> some View {
        modifier(LiquidGlassActionRoundedModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive, showsRim: showsRim))
    }

    
    func liquidGlassCapsule(clear: Bool = true, interactive: Bool = true, showsRim: Bool = true) -> some View {
        background {
            Color.clear.liquidGlassSurface(
                cornerRadius: 999,
                clear: clear,
                live: true,
                interactive: interactive,
                showsRim: showsRim
            )
        }
    }
}

struct LiquidGlassCircleModifier: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let clear: Bool
    var live: Bool = false
    var interactive: Bool = false
    var showsRim: Bool = true

    private var glassStyle: GlassStyle? { reduceTransparency ? nil : themeManager.glassStyle }

    private var skin: GlassSkin {
        glassStyle?.skin(dark: colorScheme == .dark) ?? .neutral(dark: colorScheme == .dark)
    }

    private var useClearGlass: Bool { glassStyle?.isClear == true || glassStyle == nil || clear }

    private var hdrHeadroom: Double? {
        themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
    }

    private var shadowColor: Color {
        colorScheme == .dark ? Color.black : Color(hex: "#0E2839")
    }

    private var fillGradient: LinearGradient {
        LinearGradient(colors: [skin.fillTop, skin.fillBottom], startPoint: .top, endPoint: .bottom)
    }

    @available(iOS 26.0, *)
    private func resolvedGlass() -> Glass {
        if let glassStyle {
            return glassStyle.nativeGlass(tint: nil, interactive: interactive)
        }
        return (useClearGlass ? Glass.clear : .regular).interactive(interactive)
    }

    func body(content: Content) -> some View {
        Group {
            if reduceTransparency {
                content
                    .background(themeManager.surfacePrimary, in: Circle())
                    .shadow(color: shadowColor.opacity(skin.shadowOpacity * 0.6), radius: skin.shadowRadius, x: 0, y: skin.shadowY)
            } else if #available(iOS 26.0, *) {
                content
                    .glassEffect(resolvedGlass(), in: Circle())
                    .overlay {
                        GlassGlossOverlay(shape: Circle(), showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                    }
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity),
                        radius: skin.shadowRadius,
                        x: 0,
                        y: skin.shadowY
                    )
            } else if live {
                content
                    .background { Circle().fill(fillGradient) }
                    .background {
                        GlassBackdropViewRepresentable(
                            blur: skin.blur,
                            saturation: skin.saturation,
                            style: skin.material
                        )
                        .clipShape(Circle())
                    }
                    .overlay {
                        GlassGlossOverlay(shape: Circle(), showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                    }
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity),
                        radius: skin.shadowRadius,
                        x: 0,
                        y: skin.shadowY
                    )
            } else {
                content
                    .background { Circle().fill(fillGradient) }
                    .overlay {
                        GlassGlossOverlay(shape: Circle(), showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                    }
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity * 0.8),
                        radius: skin.shadowRadius,
                        x: 0,
                        y: skin.shadowY
                    )
            }
        }
    }
}



struct LiquidGlassActionCapsuleModifier: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    let tint: Color?
    var interactive: Bool = true
    var showsRim: Bool = true

    private var shape: Capsule { Capsule(style: .continuous) }

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(shape.fill(themeManager.surfacePrimary))
        } else if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
                .overlay {
                    GlassGlossOverlay(
                        shape: shape,
                        showsRim: showsRim,
                        style: themeManager.glassStyle,
                        hdrHeadroom: themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
                    )
                }
                .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 3)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill(tint ?? .clear))
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
                .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
        }
    }
}



struct LiquidGlassActionRoundedModifier: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    let cornerRadius: CGFloat
    let tint: Color?
    var interactive: Bool = true
    var showsRim: Bool = true

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(shape.fill(themeManager.surfacePrimary))
        } else if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
                .overlay {
                    GlassGlossOverlay(
                        shape: shape,
                        showsRim: showsRim,
                        style: themeManager.glassStyle,
                        hdrHeadroom: themeManager.hdrColorEnabled ? HDRColor.glowHeadroom : nil
                    )
                }
                .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 3)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill(tint ?? .clear))
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
                .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
        }
    }
}
