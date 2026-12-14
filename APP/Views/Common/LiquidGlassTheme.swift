import SwiftUI
import UIKit

struct LiquidGlassBackdrop: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(uiImage: backdropImage)
            .resizable(resizingMode: .stretch)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var backdropImage: UIImage {
        BackdropImageCache.shared.image(
            base: UIColor(baseColor).resolvedColor(with: UITraitCollection.current),
            accent: UIColor(themeManager.accentColor).resolvedColor(with: UITraitCollection.current),
            dark: colorScheme == .dark
        )
    }

    private var baseColor: Color {
        let themed = themeManager.backgroundColor
        if themed == .clear {
            return colorScheme == .dark ? AppPalette.darkBackground : AppPalette.lightBackground
        }
        return themed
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
        guard themeManager.useCustomSurface || themeManager.useCustomBackground else { return themeManager.defaultSurfaceTint }
        let alpha = isGlassPreset ? skin.tintAlpha : (colorScheme == .dark ? 0.55 : 0.72)
        return themeManager.surfacePrimary.opacity(alpha)
    }

    private var shadowColor: Color {
        colorScheme == .dark ? Color.black : Color(hex: "#0E2839")
    }

    private var fillGradient: LinearGradient {
        LinearGradient(colors: [skin.fillTop, skin.fillBottom], startPoint: .top, endPoint: .bottom)
    }

    private var backdropFill: some View {
        ZStack {
            shape.fill(fillGradient)
            if let tint = themeManager.defaultSurfaceTint {
                shape.fill(tint)
            }
        }
    }

    private var fillColors: (top: Color, bottom: Color) {
        if themeManager.useCustomSurface || themeManager.useCustomBackground {
            let base = themeManager.surfacePrimary
            return (base.opacity(isGlassPreset ? 0.42 : 0.55), base.opacity(isGlassPreset ? 0.32 : 0.42))
        }
        return colorScheme == .dark
            ? (AppPalette.darkCard.opacity(0.40), AppPalette.darkCard.opacity(0.26))
            : (AppPalette.lightCard.opacity(0.52), AppPalette.lightCard.opacity(0.36))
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
                Image(uiImage: glossImage)
                    .resizable(resizingMode: .stretch)
                    .clipShape(shape)
            }
            .overlay {
                if showsRim {
                    shape.strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.35), lineWidth: 0.6)
                }
            }
            .overlay(themedBorder)
    }

    private var glossImage: UIImage {
        let top = UIColor(fillColors.top).resolvedColor(with: UITraitCollection.current)
        let bottom = UIColor(fillColors.bottom).resolvedColor(with: UITraitCollection.current)
        let shade = UIColor(shadeColor).resolvedColor(with: UITraitCollection.current)
        return GlossBackgroundCache.shared.image(top: top, bottom: bottom, shade: shade, dark: colorScheme == .dark)
    }

    private func mix(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let ua = UIColor(a).resolvedColor(with: UITraitCollection.current)
        let ub = UIColor(b).resolvedColor(with: UITraitCollection.current)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        ua.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        ub.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t = CGFloat(max(0, min(1, t)))
        return Color(
            red: Double(r1 + (r2 - r1) * t),
            green: Double(g1 + (g2 - g1) * t),
            blue: Double(b1 + (b2 - b1) * t),
            opacity: Double(a1 + (a2 - a1) * t)
        )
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
                        radius: isFastScrolling ? 0 : skin.shadowRadius,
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
                        radius: flat ? 0 : (isFastScrolling ? 0 : skin.shadowRadius),
                        x: 0,
                        y: flat ? 0 : skin.shadowY
                    )
            } else if live {
                content
                    .background { backdropFill }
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
                        radius: flat ? 0 : (isFastScrolling ? 0 : skin.shadowRadius),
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
    @Environment(\.isFastScrolling) private var isFastScrolling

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

    private var backdropFill: some View {
        ZStack {
            Circle().fill(fillGradient)
            if let tint = themeManager.defaultSurfaceTint {
                Circle().fill(tint)
            }
        }
    }

    @available(iOS 26.0, *)
    private func resolvedGlass() -> Glass {
        if let glassStyle {
            return glassStyle.nativeGlass(tint: nil, interactive: interactive)
        }
        return (useClearGlass ? Glass.clear : .regular)
            .tint(themeManager.defaultSurfaceTint)
            .interactive(interactive)
    }

    func body(content: Content) -> some View {
        Group {
            if reduceTransparency {
                content
                    .background(themeManager.surfacePrimary, in: Circle())
                    .shadow(color: shadowColor.opacity(skin.shadowOpacity * 0.6), radius: isFastScrolling ? 0 : skin.shadowRadius, x: 0, y: skin.shadowY)
            } else if #available(iOS 26.0, *) {
                content
                    .glassEffect(resolvedGlass(), in: Circle())
                    .overlay {
                        GlassGlossOverlay(shape: Circle(), showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                    }
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity),
                        radius: isFastScrolling ? 0 : skin.shadowRadius,
                        x: 0,
                        y: skin.shadowY
                    )
            } else if live {
                content
                    .background { backdropFill }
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
                        radius: isFastScrolling ? 0 : skin.shadowRadius,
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
                        radius: isFastScrolling ? 0 : skin.shadowRadius,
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
                .shadow(color: Color.black.opacity(0.16), radius: isFastScrolling ? 0 : 8, x: 0, y: 3)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill(tint ?? .clear))
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
                .shadow(color: Color.black.opacity(0.12), radius: isFastScrolling ? 0 : 6, x: 0, y: 2)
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
                .shadow(color: Color.black.opacity(0.16), radius: isFastScrolling ? 0 : 8, x: 0, y: 3)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill(tint ?? .clear))
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
                .shadow(color: Color.black.opacity(0.12), radius: isFastScrolling ? 0 : 6, x: 0, y: 2)
        }
    }
}

final class GlossBackgroundCache {
    static let shared = GlossBackgroundCache()
    private var cache: [String: UIImage] = [:]
    private let lock = NSLock()

    func image(top: UIColor, bottom: UIColor, shade: UIColor, dark: Bool) -> UIImage {
        let key = "\(dark)-\(hex(top))-\(hex(bottom))-\(hex(shade))"
        lock.lock()
        if let cached = cache[key] { lock.unlock(); return cached }
        lock.unlock()

        let made = render(top: top, bottom: bottom, shade: shade, dark: dark)
        lock.lock()
        cache[key] = made
        lock.unlock()
        return made
    }

    private func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%.3f-%.3f-%.3f-%.3f", r, g, b, a)
    }

    private func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 + (r2 - r1) * t,
            green: g1 + (g2 - g1) * t,
            blue: b1 + (b2 - b1) * t,
            alpha: a1 + (a2 - a1) * t
        )
    }

    private func render(top: UIColor, bottom: UIColor, shade: UIColor, dark: Bool) -> UIImage {
        let size = CGSize(width: 8, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = [
                mix(top, .white, dark ? 0.10 : 0.30),
                mix(top, .white, dark ? 0.05 : 0.16),
                top,
                mix(top, bottom, 0.55),
                bottom,
                mix(bottom, shade, dark ? 0.28 : 0.10)
            ].map { $0.cgColor }
            let locations: [CGFloat] = [0, 0.07, 0.30, 0.64, 0.86, 1.0]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locations) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: size.height),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
        }
    }
}

final class BackdropImageCache {
    static let shared = BackdropImageCache()
    private var cache: [String: UIImage] = [:]
    private let lock = NSLock()

    func image(base: UIColor, accent: UIColor, dark: Bool) -> UIImage {
        let key = "\(dark)-\(hex(base))-\(hex(accent))"
        lock.lock()
        if let cached = cache[key] { lock.unlock(); return cached }
        lock.unlock()

        let made = render(base: base, accent: accent, dark: dark)
        lock.lock()
        cache[key] = made
        lock.unlock()
        return made
    }

    private func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%.3f-%.3f-%.3f-%.3f", r, g, b, a)
    }

    private func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 + (r2 - r1) * t,
            green: g1 + (g2 - g1) * t,
            blue: b1 + (b2 - b1) * t,
            alpha: a1 + (a2 - a1) * t
        )
    }

    private func render(base: UIColor, accent: UIColor, dark: Bool) -> UIImage {
        let size = CGSize(width: 64, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let top = mix(base, .white, dark ? 0.05 : 0.16)
            let bottom = mix(base, .black, dark ? 0.30 : 0.06)
            let colors = [top, base, bottom].map { $0.cgColor }
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.48, 1]) {
                cg.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: 0, y: size.height),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            let glow = mix(base, accent, dark ? 0.16 : 0.10)
            if let radial = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [glow.cgColor, glow.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1]) {
                cg.drawRadialGradient(
                    radial,
                    startCenter: CGPoint(x: size.width * 0.2, y: size.height * 0.1),
                    startRadius: 0,
                    endCenter: CGPoint(x: size.width * 0.2, y: size.height * 0.1),
                    endRadius: size.width * 0.9,
                    options: []
                )
            }
        }
    }
}

final class GlassHighlightCache {
    static let shared = GlassHighlightCache()
    private var images: [String: UIImage] = [:]
    private let lock = NSLock()

    func image(dark: Bool) -> UIImage {
        let key = dark ? "dark" : "light"
        lock.lock()
        if let cached = images[key] { lock.unlock(); return cached }
        lock.unlock()

        let size = CGSize(width: 64, height: 160)
        let renderer = UIGraphicsImageRenderer(size: size)
        let made = renderer.image { ctx in
            let cg = ctx.cgContext
            let top = UIColor.white.withAlphaComponent(dark ? 0.09 : 0.20).cgColor
            let sheen = UIColor.white.withAlphaComponent(dark ? 0.02 : 0.05).cgColor
            let clear = UIColor.clear.cgColor
            let bottom = UIColor.white.withAlphaComponent(dark ? 0.01 : 0.02).cgColor
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [top, sheen, clear, clear, bottom] as CFArray,
                locations: [0, 0.10, 0.32, 0.80, 1]
            ) {
                cg.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: 0, y: size.height),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            let spot = UIColor.white.withAlphaComponent(dark ? 0.05 : 0.10).cgColor
            if let radial = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [spot, UIColor.clear.cgColor] as CFArray,
                locations: [0, 1]
            ) {
                cg.drawRadialGradient(
                    radial,
                    startCenter: CGPoint(x: size.width * 0.22, y: size.height * 0.06),
                    startRadius: 0,
                    endCenter: CGPoint(x: size.width * 0.22, y: size.height * 0.06),
                    endRadius: size.width * 1.1,
                    options: []
                )
            }
        }
        lock.lock()
        images[key] = made
        lock.unlock()
        return made
    }
}

extension View {
    func cachedGlassHighlight(cornerRadius: CGFloat) -> some View {
        background {
            GeometryReader { _ in
                Image(uiImage: GlassHighlightCache.shared.image(dark: false))
                    .resizable(resizingMode: .stretch)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .allowsHitTesting(false)
        }
    }
}
