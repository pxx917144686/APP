import SwiftUI
import UIKit

struct LiquidGlassBackdrop: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    var animated: Bool = true

    var body: some View {
        ZStack {
            Rectangle()
                .fill(baseColor)

            if usesMetalBackdrop {
                metalBackdrop
            } else if let style = themeManager.glassStyle {
                GlassBackdropLayer(style: style, animated: animated)
                    .environmentObject(themeManager)
            } else {
                depthGradient
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var usesMetalBackdrop: Bool {
        themeManager.graphicsAcceleration && MetalBackdropSupport.isBackdropAccelerationAvailable
    }

    private var isDark: Bool { colorScheme == .dark }
    private var hasGlassStyle: Bool { themeManager.glassStyle != nil }

    private var metalBackdrop: some View {
        ZStack {
            MetalBackdropView(
                baseColor: baseColor,
                accentColor: themeManager.accentColor,
                cloudColor: isDark ? Color(hex: "#1E5E86") : Color(hex: "#A8CBE2"),
                depthTop: depthTopColor,
                depthBottom: depthBottomColor,
                shadeColor: shadeColor,
                strength: themeManager.glassStyle?.backdropOpacity(dark: isDark) ?? 0,
                sheen: themeManager.glassStyle?.backdropSheen(dark: isDark) ?? 0,
                depthMid: hasGlassStyle ? 0.38 : (isDark ? 0.30 : 0.34),
                topEnd: hasGlassStyle ? 0.42 : 1,
                shadeStart: hasGlassStyle ? 0.58 : 1,
                hdrEnabled: themeManager.hdrColorEnabled
            )

            if let style = themeManager.glassStyle,
               style.usesWater,
               themeManager.waterEffectEnabled {
                LiquidWaterLayer(paused: !animated)
                    .environmentObject(themeManager)
            }
        }
    }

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
    var animated: Bool = true

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let dark = colorScheme == .dark
            let strength = style.backdropOpacity(dark: dark)

            ZStack {
                depth(dark: dark)

                cloud(themeManager.accentColor, diameter: size.width * 1.05, opacity: strength)
                    .offset(x: -size.width * 0.34, y: -size.height * 0.20)

                cloud(Color.cyan, diameter: size.width * 0.86, opacity: strength * 0.55)
                    .offset(x: size.width * 0.40, y: size.height * 0.02)

                cloud(dark ? Color(hex: "#1E5E86") : Color(hex: "#A8CBE2"),
                      diameter: size.width * 0.78,
                      opacity: strength * 0.48)
                    .offset(x: size.width * 0.02, y: size.height * 0.55)

                topLight(dark: dark)

                bottomShade(dark: dark)

                if style.usesWater && themeManager.waterEffectEnabled {
                    LiquidWaterLayer(paused: !animated)
                        .environmentObject(themeManager)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func depth(dark: Bool) -> some View {
        LinearGradient(
            stops: [
                .init(color: Color.white.opacity(dark ? 0.05 : 0.22), location: 0),
                .init(color: Color.clear, location: 0.38),
                .init(color: (dark ? Color.black : Color(hex: "#7E9AAB")).opacity(dark ? 0.34 : 0.30), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func topLight(dark: Bool) -> some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(style.backdropSheen(dark: dark)),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.42)
                )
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

    private func cloud(_ color: Color, diameter: CGFloat, opacity: Double) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    stops: [
                        .init(color: color.opacity(opacity), location: 0),
                        .init(color: color.opacity(opacity * 0.82), location: 0.36),
                        .init(color: color.opacity(opacity * 0.42), location: 0.66),
                        .init(color: color.opacity(opacity * 0.12), location: 0.88),
                        .init(color: color.opacity(0), location: 1)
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

    private var skin: GlassSkin {
        glassStyle?.skin(dark: colorScheme == .dark) ?? .neutral(dark: colorScheme == .dark)
    }

    private var useClearGlass: Bool { glassStyle?.isClear == true || (glassStyle == nil && clear) }

    private var surfaceTint: Color? {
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
            : (Color.white.opacity(0.80), Color.white.opacity(0.62))
    }

    private var staticFill: LinearGradient {
        LinearGradient(colors: [fillColors.top, fillColors.bottom], startPoint: .top, endPoint: .bottom)
    }

    private var usesMetalSurface: Bool {
        !flat && themeManager.graphicsAcceleration && MetalBackdropSupport.isCardAccelerationAvailable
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
        Group {
            if usesMetalSurface {
                content
                    .background {
                        MetalCardSurface(
                            fillTop: fillColors.top,
                            fillBottom: fillColors.bottom,
                            sheen: skin.sheen,
                            specular: (glassStyle == .glossy || glassStyle == nil) ? skin.specular : 0,
                            shade: skin.shade,
                            shadeColor: shadeColor,
                            hdrEnabled: themeManager.hdrColorEnabled
                        )
                    }
                    .clipShape(shape)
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
                        GlassGlossOverlay(shape: shape, showsRim: showsRim, style: glassStyle, rimOnly: true)
                    }
                    .overlay(themedBorder)
            } else {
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
                        GlassGlossOverlay(shape: shape, showsRim: showsRim, style: glassStyle)
                    }
                    .overlay(themedBorder)
            }
        }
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
                        color: flat ? Color.clear : shadowColor.opacity(skin.shadowOpacity * 0.6),
                        radius: flat ? 0 : skin.shadowRadius,
                        x: 0,
                        y: flat ? 0 : skin.shadowY
                    )
            } else if solid {
                solidSurface(content)
            } else if #available(iOS 26.0, *) {
                content
                    .glassEffect(resolvedGlass(), in: shape)
                    .overlay {
                        if !flat {
                            GlassGlossOverlay(shape: shape, showsRim: showsRim, style: glassStyle)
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
                            GlassGlossOverlay(shape: shape, showsRim: showsRim, style: glassStyle)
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

    private var useClearGlass: Bool { glassStyle?.isClear == true || (glassStyle == nil && clear) }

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
                        GlassGlossOverlay(shape: Circle(), showsRim: showsRim, style: glassStyle)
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
                        GlassGlossOverlay(shape: Circle(), showsRim: showsRim, style: glassStyle)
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
                        GlassGlossOverlay(shape: Circle(), showsRim: showsRim, style: glassStyle)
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

struct LiquidWaterLayer: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var paused: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: reduceMotion || paused)) { timeline in
            Canvas { context, size in
                guard size.width > 1, size.height > 1 else { return }
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                drawCaustics(context: context, size: size, time: time)
                drawRipples(context: context, size: size, time: time)
            }
            .blendMode(.plusLighter)
            .opacity(0.55)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawCaustics(context: GraphicsContext, size: CGSize, time: TimeInterval) {
        var blurred = context
        blurred.addFilter(.blur(radius: 9))

        for index in 0..<5 {
            let base = size.height * (0.14 + CGFloat(index) * 0.17)
            let amplitude = 10 + CGFloat(index) * 4
            let speed = 0.30 + Double(index) * 0.045
            var path = Path()
            var started = false
            var x = -24.0
            while x <= Double(size.width) + 24 {
                let u = x / Double(max(size.width, 1))
                let y = Double(base)
                    + sin(u * 6.1 + time * speed + Double(index) * 1.7) * Double(amplitude)
                    + sin(u * 2.2 - time * speed * 0.7 + Double(index) * 0.9) * Double(amplitude) * 0.55
                let point = CGPoint(x: x, y: y)
                if started { path.addLine(to: point) } else { path.move(to: point); started = true }
                x += 9
            }

            let gradient = Gradient(colors: [
                themeManager.accentColor.opacity(0.0),
                themeManager.accentColor.opacity(0.24),
                Color.white.opacity(0.20),
                Color.cyan.opacity(0.14),
                themeManager.accentColor.opacity(0.0)
            ])
            blurred.stroke(
                path,
                with: .linearGradient(
                    gradient,
                    startPoint: CGPoint(x: 0, y: base),
                    endPoint: CGPoint(x: size.width, y: base)
                ),
                lineWidth: 1.4 + CGFloat(index) * 0.45
            )
        }
    }

    private func drawRipples(context: GraphicsContext, size: CGSize, time: TimeInterval) {
        let center = CGPoint(x: size.width * 0.52, y: size.height * 0.36)
        for index in 0..<3 {
            let progress = (time * 0.10 + Double(index) / 3.0).truncatingRemainder(dividingBy: 1.0)
            let radius = size.width * (0.10 + progress * 0.46)
            let rect = CGRect(
                x: center.x - radius,
                y: center.y - radius * 0.62,
                width: radius * 2,
                height: radius * 1.24
            )
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(Color.white.opacity(0.10 * (1.0 - progress))),
                lineWidth: 0.8
            )
        }
    }
}
