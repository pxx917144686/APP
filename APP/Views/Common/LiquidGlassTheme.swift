import SwiftUI
import UIKit

struct LiquidGlassBackdrop: View {
    @Environment(ThemeManager.self) private var themeManager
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
            dark: colorScheme == .dark,
            style: themeManager.glassStyle,
            backdrop: themeManager.activePreset?.backdrop(isDark: colorScheme == .dark)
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

struct LiquidGlassSurfaceModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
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
    var floating: Bool = true
    var recipe: GlassRecipeMaterial? = nil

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

    private var systemGlassActive: Bool {
        if #available(iOS 26.0, *), glassStyle?.usesSystemGlass != false { return true }
        return false
    }

    private var activeRecipe: GlassRecipeMaterial? {
        guard themeManager.liquidGlassEnabled, !reduceTransparency, !flat, !solid, !isFastScrolling else {
            return nil
        }
        if systemGlassActive { return recipe }
        guard live || glassStyle != nil else { return nil }
        return recipe ?? (useClearGlass ? .clear : .regular)
    }

    private var surfaceTint: Color? {

        if glassStyle?.isClear == true, themeManager.presetCardOpacity == nil { return nil }
        guard themeManager.useCustomSurface || themeManager.useCustomBackground else { return themeManager.defaultSurfaceTint }
        let alpha = (themeManager.presetCardOpacity ?? (isGlassPreset ? skin.tintAlpha : (colorScheme == .dark ? 0.55 : 0.72))) * themeManager.glassIntensity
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
            if let tint = themeManager.presetCardTint ?? themeManager.defaultSurfaceTint {
                shape.fill(tint)
            }
        }
    }

    private var fillColors: (top: Color, bottom: Color) {
        if themeManager.useCustomSurface || themeManager.useCustomBackground {
            let base = themeManager.surfacePrimary
            let top = themeManager.presetCardOpacity ?? (isGlassPreset ? 0.42 : 0.55)
            return (base.opacity(top), base.opacity(top * 0.72))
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

    private var presetBackdrop: ThemeBackdrop? {
        themeManager.activePreset?.backdrop(isDark: colorScheme == .dark)
    }

    @ViewBuilder
    private var themedBorder: some View {
        if showsRim, themeManager.useCustomBorder, presetBackdrop != nil || !isGlassPreset {
            shape.strokeBorder(
                themeManager.borderPrimary.opacity(presetBackdrop != nil ? 0.55 : 0.55 * themeManager.glassIntensity),
                lineWidth: presetBackdrop != nil ? 0.8 : 0.6
            )
        }
    }

    @available(iOS 26.0, *)
    private func resolvedGlass() -> Glass {
        if themeManager.presetCardOpacity != nil {
            return (glassStyle?.usesSystemBase == true ? Glass.regular : Glass.clear)
                .tint(surfaceTint)
                .interactive(interactive)
        }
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

    private func solidGradientSurface(_ content: Content) -> some View {
        content
            .background {
                Image(uiImage: glossImage)
                    .resizable(resizingMode: .stretch)
                    .clipShape(shape)
            }
            .overlay {
                if showsRim {
                    GlassGlossOverlay(
                        shape: shape,
                        intensity: themeManager.glassIntensity,
                        showsRim: showsRim,
                        style: glassStyle,
                        hdrHeadroom: hdrHeadroom
                    )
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
            if flat || !themeManager.liquidGlassEnabled {
                content
                    .background(themeManager.surfacePrimary, in: shape)
                    .overlay(themedBorder)
            } else if reduceTransparency {
                content
                    .background(themeManager.surfacePrimary, in: shape)
                    .overlay(themedBorder)
            } else if solid {
                solidGradientSurface(content)
            } else if isFastScrolling {
                // Degrade by dropping only the live blur — the backdrop behind cards is
                // static while scrolling, so the translucent gradient alone reads
                // almost identically. An opaque fill here made every card flash.
                content
                    .background { backdropFill }
                    .overlay(themedBorder)
            } else if #available(iOS 26.0, *), glassStyle?.usesSystemGlass != false {
                content
                    .glassEffect(resolvedGlass(), in: shape)
                    .overlay(themedBorder)
            } else if live || glassStyle != nil {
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
                        if !flat, activeRecipe == nil {
                            GlassGlossOverlay(shape: shape, intensity: themeManager.glassIntensity, showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                        }
                    }
                    .overlay(themedBorder)
            } else {
                solidSurface(content)
            }
        }
        .background {
            if floating, themeManager.liquidGlassEnabled, !reduceTransparency, !flat {
                let intensity = min(1, max(0, (themeManager.glassIntensity * 4).rounded() / 4))
                let light = colorScheme != .dark
                let ambientBlur = (light ? 44 : skin.shadowRadius * 1.8) * intensity
                let ambientOpacity = (light ? 0.16 : skin.shadowOpacity * 0.85) * intensity
                let dropBlur = (light ? 30 : skin.shadowRadius * 1.3) * intensity
                let dropX = (light ? 3 : skin.shadowY * 0.35) * intensity
                let dropY = (light ? 15 : skin.shadowY * 1.7) * intensity
                let dropOpacity = (light ? 0.24 : skin.shadowOpacity * 1.3) * intensity
                CachedShadowBackground(
                    cornerRadius: cornerRadius,
                    blur: ambientBlur,
                    offsetX: 0,
                    offsetY: 0,
                    color: shadowColor,
                    opacity: min(1, ambientOpacity)
                )
                CachedShadowBackground(
                    cornerRadius: cornerRadius,
                    blur: dropBlur,
                    offsetX: dropX,
                    offsetY: dropY,
                    color: shadowColor,
                    opacity: min(1, dropOpacity)
                )
            }
        }
        .glassRecipeEffect(
            activeRecipe,
            cornerRadius: cornerRadius,
            intensity: themeManager.glassIntensity,
            showsRim: showsRim
        )
    }
}

extension View {
    func liquidGlassSurface(cornerRadius: CGFloat = 16, clear: Bool = false, live: Bool = false, interactive: Bool = false, solid: Bool = false, showsRim: Bool = true, flat: Bool = false, floating: Bool = true, recipe: GlassRecipeMaterial? = nil) -> some View {
        modifier(LiquidGlassSurfaceModifier(cornerRadius: cornerRadius, clear: clear, live: live, interactive: interactive, solid: solid, showsRim: showsRim, flat: flat, floating: floating, recipe: recipe))
    }

    func liquidGlassCircle(clear: Bool = false, live: Bool = false, interactive: Bool = false, showsRim: Bool = true, recipe: GlassRecipeMaterial? = nil) -> some View {
        modifier(LiquidGlassCircleModifier(clear: clear, live: live, interactive: interactive, showsRim: showsRim, recipe: recipe))
    }

    func liquidGlassActionCapsule(tint: Color? = nil, interactive: Bool = true, showsRim: Bool = true, recipe: GlassRecipeMaterial? = nil) -> some View {
        modifier(LiquidGlassActionCapsuleModifier(tint: tint, interactive: interactive, showsRim: showsRim, recipe: recipe))
    }

    func glassListBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background {
                LiquidGlassBackdrop()
                    .ignoresSafeArea()
            }
    }

    func glassPresentationBackground() -> some View {
        self.presentationBackground {
            LiquidGlassBackdrop()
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

    func liquidGlassActionRounded(cornerRadius: CGFloat, tint: Color? = nil, interactive: Bool = true, showsRim: Bool = true, recipe: GlassRecipeMaterial? = nil) -> some View {
        modifier(LiquidGlassActionRoundedModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive, showsRim: showsRim, recipe: recipe))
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
            .allowsHitTesting(false)
        }
    }
}

struct LiquidGlassCircleModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    let clear: Bool
    var live: Bool = false
    var interactive: Bool = false
    var showsRim: Bool = true
    var recipe: GlassRecipeMaterial? = nil

    private var glassStyle: GlassStyle? { reduceTransparency ? nil : themeManager.glassStyle }

    private var skin: GlassSkin {
        glassStyle?.skin(dark: colorScheme == .dark) ?? .neutral(dark: colorScheme == .dark)
    }

    private var useClearGlass: Bool { glassStyle?.isClear == true || glassStyle == nil || clear }

    private var systemGlassActive: Bool {
        if #available(iOS 26.0, *), glassStyle?.usesSystemGlass != false { return true }
        return false
    }

    private var activeRecipe: GlassRecipeMaterial? {
        guard themeManager.liquidGlassEnabled, !reduceTransparency, !isFastScrolling else { return nil }
        if systemGlassActive { return recipe }
        guard live || glassStyle != nil else { return nil }
        return recipe ?? (useClearGlass ? .clear : .regular)
    }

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
            if let tint = themeManager.presetCardTint ?? themeManager.defaultSurfaceTint {
                Circle().fill(tint)
            }
        }
    }

    @available(iOS 26.0, *)
    private func resolvedGlass() -> Glass {
        if themeManager.presetCardOpacity != nil {
            return (glassStyle?.usesSystemBase == true ? Glass.regular : Glass.clear)
                .tint(themeManager.presetCardTint)
                .interactive(interactive)
        }
        if let glassStyle {
            return glassStyle.nativeGlass(tint: nil, interactive: interactive)
        }
        return (useClearGlass ? Glass.clear : .regular)
            .tint(themeManager.presetCardTint ?? themeManager.defaultSurfaceTint)
            .interactive(interactive)
    }

    func body(content: Content) -> some View {
        Group {
            if reduceTransparency || !themeManager.liquidGlassEnabled {
                content
                    .background(themeManager.surfacePrimary, in: Circle())
                    .shadow(color: shadowColor.opacity(skin.shadowOpacity * 0.6 * themeManager.glassIntensity), radius: skin.shadowRadius, x: skin.shadowY * 0.45, y: skin.shadowY)
            } else if isFastScrolling {
                // Blur-free fallback that still matches the glass look (see surface modifier).
                content
                    .background { backdropFill }
                    .shadow(color: shadowColor.opacity(skin.shadowOpacity * 0.6 * themeManager.glassIntensity), radius: skin.shadowRadius, x: skin.shadowY * 0.45, y: skin.shadowY)
            } else if #available(iOS 26.0, *), glassStyle?.usesSystemGlass != false {
                content
                    .glassEffect(resolvedGlass(), in: Circle())
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity * themeManager.glassIntensity),
                        radius: skin.shadowRadius,
                        x: skin.shadowY * 0.45,
                        y: skin.shadowY
                    )
            } else if live || glassStyle != nil {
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
                        if activeRecipe == nil {
                            GlassGlossOverlay(shape: Circle(), intensity: themeManager.glassIntensity, showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                        }
                    }
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity * themeManager.glassIntensity),
                        radius: skin.shadowRadius,
                        x: skin.shadowY * 0.45,
                        y: skin.shadowY
                    )
            } else {
                content
                    .background { Circle().fill(fillGradient) }
                    .overlay {
                        GlassGlossOverlay(shape: Circle(), intensity: themeManager.glassIntensity, showsRim: showsRim, style: glassStyle, hdrHeadroom: hdrHeadroom)
                    }
                    .shadow(
                        color: shadowColor.opacity(skin.shadowOpacity * 0.8 * themeManager.glassIntensity),
                        radius: skin.shadowRadius,
                        x: skin.shadowY * 0.45,
                        y: skin.shadowY
                    )
            }
        }
        .glassRecipeEffect(activeRecipe, cornerRadius: 0, intensity: themeManager.glassIntensity, capsule: true, showsRim: showsRim)
    }
}

struct LiquidGlassActionCapsuleModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    let tint: Color?
    var interactive: Bool = true
    var showsRim: Bool = true
    var recipe: GlassRecipeMaterial? = nil

    private var shape: Capsule { Capsule(style: .continuous) }

    private var effectiveTint: Color? { tint ?? themeManager.presetCardTint }

    private var systemGlassActive: Bool {
        if #available(iOS 26.0, *), themeManager.glassStyle?.usesSystemGlass != false { return true }
        return false
    }

    private var activeRecipe: GlassRecipeMaterial? {
        guard themeManager.liquidGlassEnabled, !reduceTransparency, !isFastScrolling else { return nil }
        if systemGlassActive { return recipe }
        return recipe ?? (effectiveTint == nil ? .clear : .regular)
    }

    @available(iOS 26.0, *)
    private var resolvedGlass: Glass {
        if themeManager.presetCardOpacity != nil {
            return (themeManager.glassStyle?.usesSystemBase == true ? Glass.regular : Glass.clear)
                .tint(effectiveTint)
                .interactive(interactive)
        }
        if let style = themeManager.glassStyle {
            return style.nativeGlass(tint: effectiveTint, interactive: interactive)
        }
        return (themeManager.liquidGlassEnabled ? Glass.clear : Glass.regular)
            .tint(effectiveTint)
            .interactive(interactive)
    }

    func body(content: Content) -> some View {
        Group {
            if isFastScrolling {
                // Blur-free approximation of the glass branch below: same tint layer,
                // same rim — only the material blur is dropped, so the flip doesn't flash.
                content
                    .background(shape.fill(tint ?? .clear))
                    .background(shape.fill(themeManager.surfaceSecondary))
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
            } else if reduceTransparency || !themeManager.liquidGlassEnabled {
                content
                    .background(shape.fill(tint ?? .clear))
                    .background(shape.fill(themeManager.surfaceSecondary))
            } else if #available(iOS 26.0, *), themeManager.glassStyle?.usesSystemGlass != false {
                content
                    .glassEffect(resolvedGlass, in: shape)
            } else {
                content
                    .background(themeManager.glassMaterial, in: shape)
                    .background(shape.fill(effectiveTint ?? .clear))
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
            }
        }
        .glassRecipeEffect(
            activeRecipe,
            cornerRadius: 0,
            intensity: themeManager.glassIntensity,
            capsule: true,
            showsRim: showsRim
        )
    }
}

struct LiquidGlassActionRoundedModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    let cornerRadius: CGFloat
    let tint: Color?
    var interactive: Bool = true
    var showsRim: Bool = true
    var recipe: GlassRecipeMaterial? = nil

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var effectiveTint: Color? { tint ?? themeManager.presetCardTint }

    private var systemGlassActive: Bool {
        if #available(iOS 26.0, *), themeManager.glassStyle?.usesSystemGlass != false { return true }
        return false
    }

    private var activeRecipe: GlassRecipeMaterial? {
        guard themeManager.liquidGlassEnabled, !reduceTransparency, !isFastScrolling else { return nil }
        if systemGlassActive { return recipe }
        return recipe ?? (effectiveTint == nil ? .clear : .regular)
    }

    @available(iOS 26.0, *)
    private var resolvedGlass: Glass {
        if themeManager.presetCardOpacity != nil {
            return (themeManager.glassStyle?.usesSystemBase == true ? Glass.regular : Glass.clear)
                .tint(effectiveTint)
                .interactive(interactive)
        }
        if let style = themeManager.glassStyle {
            return style.nativeGlass(tint: effectiveTint, interactive: interactive)
        }
        return (themeManager.liquidGlassEnabled ? Glass.clear : Glass.regular)
            .tint(effectiveTint)
            .interactive(interactive)
    }

    func body(content: Content) -> some View {
        Group {
            if isFastScrolling {
                // Blur-free approximation of the glass branch below (see capsule modifier).
                content
                    .background(shape.fill(tint ?? .clear))
                    .background(shape.fill(themeManager.surfaceSecondary))
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
            } else if reduceTransparency || !themeManager.liquidGlassEnabled {
                content
                    .background(shape.fill(tint ?? .clear))
                    .background(shape.fill(themeManager.surfaceSecondary))
            } else if #available(iOS 26.0, *), themeManager.glassStyle?.usesSystemGlass != false {
                content
                    .glassEffect(resolvedGlass, in: shape)
            } else {
                content
                    .background(themeManager.glassMaterial, in: shape)
                    .background(shape.fill(effectiveTint ?? .clear))
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7))
            }
        }
        .glassRecipeEffect(
            activeRecipe,
            cornerRadius: cornerRadius,
            intensity: themeManager.glassIntensity,
            showsRim: showsRim
        )
    }
}

private func estimatedImageCost(_ image: UIImage) -> Int {
    guard let cg = image.cgImage else { return 1 }
    return max(1, cg.bytesPerRow * cg.height)
}

final class ShadowImageCache {
    static let shared = ShadowImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private let lock = NSLock()

    init() {
        cache.countLimit = 256
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    func image(cornerRadius: CGFloat, blur: CGFloat, offsetX: CGFloat, offsetY: CGFloat, color: UIColor, opacity: Double) -> UIImage {
        let key = "\(Int(cornerRadius.rounded()))-\(Int(blur.rounded()))-\(Int(offsetX.rounded()))-\(Int(offsetY.rounded()))-\(Int((opacity * 100).rounded()))-\(Self.colorSignature(color))" as NSString
        lock.lock()
        if let cached = cache.object(forKey: key) { lock.unlock(); return cached }
        lock.unlock()

        let made = render(cornerRadius: cornerRadius, blur: blur, offsetX: offsetX, offsetY: offsetY, color: color, opacity: opacity)
        lock.lock()
        cache.setObject(made, forKey: key, cost: estimatedImageCost(made))
        lock.unlock()
        return made
    }

    private static func colorSignature(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%.3f-%.3f-%.3f-%.3f", r, g, b, a)
    }

    private func render(cornerRadius: CGFloat, blur: CGFloat, offsetX: CGFloat, offsetY: CGFloat, color: UIColor, opacity: Double) -> UIImage {
        let r = max(cornerRadius, 0)
        let b = max(blur, 0)
        let pad = b + max(abs(offsetX), abs(offsetY)) + 1
        let core = r * 2 + 1
        let side = core + pad * 2
        let size = CGSize(width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(x: pad, y: pad, width: core, height: core)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: r)
            cg.setShadow(offset: CGSize(width: offsetX, height: offsetY), blur: b, color: color.withAlphaComponent(opacity).cgColor)
            cg.addPath(path.cgPath)
            cg.setFillColor(UIColor.black.cgColor)
            cg.fillPath()
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            cg.setBlendMode(.clear)
            cg.addPath(path.cgPath)
            cg.fillPath()
        }
    }
}

struct CachedShadowBackground: View {
    let cornerRadius: CGFloat
    let blur: CGFloat
    var offsetX: CGFloat = 0
    let offsetY: CGFloat
    let color: Color
    let opacity: Double

    var body: some View {
        if opacity > 0.001, blur > 0.5 {
            let resolved = UIColor(color).resolvedColor(with: UITraitCollection.current)
            let img = ShadowImageCache.shared.image(cornerRadius: cornerRadius, blur: blur, offsetX: offsetX, offsetY: offsetY, color: resolved, opacity: opacity)
            let pad = blur + max(abs(offsetX), abs(offsetY)) + 1
            let cap = cornerRadius + pad
            Image(uiImage: img)
                .resizable(capInsets: EdgeInsets(top: cap, leading: cap, bottom: cap, trailing: cap), resizingMode: .stretch)
                .padding(-pad)
        }
    }
}

final class GlossBackgroundCache {
    static let shared = GlossBackgroundCache()
    private let cache = NSCache<NSString, UIImage>()
    private let lock = NSLock()

    init() {
        cache.countLimit = 64
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    func warm(dark: Bool) {
        let base = UIColor(AppPalette.darkCard).resolvedColor(with: UITraitCollection.current)
        let lightBase = UIColor(AppPalette.lightCard).resolvedColor(with: UITraitCollection.current)
        let shade = UIColor(dark ? Color.black : Color(hex: "#24404F")).resolvedColor(with: UITraitCollection.current)
        let top = dark ? base.withAlphaComponent(0.40) : lightBase.withAlphaComponent(0.52)
        let bottom = dark ? base.withAlphaComponent(0.26) : lightBase.withAlphaComponent(0.36)
        _ = image(top: top, bottom: bottom, shade: shade, dark: dark)
    }

    func image(top: UIColor, bottom: UIColor, shade: UIColor, dark: Bool) -> UIImage {
        let key = "\(dark)-\(hex(top))-\(hex(bottom))-\(hex(shade))" as NSString
        lock.lock()
        if let cached = cache.object(forKey: key) { lock.unlock(); return cached }
        lock.unlock()

        let made = render(top: top, bottom: bottom, shade: shade, dark: dark)
        lock.lock()
        cache.setObject(made, forKey: key, cost: estimatedImageCost(made))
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
    private let cache = NSCache<NSString, UIImage>()
    private let lock = NSLock()

    init() {
        cache.countLimit = 64
        cache.totalCostLimit = 24 * 1024 * 1024
    }

    func warm(dark: Bool, accent: UIColor) {
        let base = UIColor(dark ? AppPalette.darkBackground : AppPalette.lightBackground)
            .resolvedColor(with: UITraitCollection.current)
        _ = image(base: base, accent: accent, dark: dark, style: nil, backdrop: nil)
    }

    func image(base: UIColor, accent: UIColor, dark: Bool, style: GlassStyle? = nil, backdrop: ThemeBackdrop? = nil) -> UIImage {
        let key = "\(dark)-\(hex(base))-\(hex(accent))-\(style?.rawValue ?? "none")-\(backdrop?.signature ?? "none")" as NSString
        lock.lock()
        if let cached = cache.object(forKey: key) { lock.unlock(); return cached }
        lock.unlock()

        let made = render(base: base, accent: accent, dark: dark, style: style, backdrop: backdrop)
        lock.lock()
        cache.setObject(made, forKey: key, cost: estimatedImageCost(made))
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

    private func render(base: UIColor, accent: UIColor, dark: Bool, style: GlassStyle? = nil, backdrop: ThemeBackdrop? = nil) -> UIImage {
        if let backdrop {
            return renderBackdrop(backdrop)
        }
        let size = CGSize(width: 64, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        let sheenBoost: CGFloat = {
            switch style {
            case .glossy: return 1.5
            case .clear: return 0.5
            default: return 1
            }
        }()
        let glowBoost: CGFloat = {
            switch style {
            case .glossy: return 1.4
            case .clear: return 0.5
            default: return 1
            }
        }()
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let top = mix(base, .white, (dark ? 0.05 : 0.16) * sheenBoost)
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
            let glow = mix(base, accent, (dark ? 0.16 : 0.10) * glowBoost)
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

    private func renderBackdrop(_ backdrop: ThemeBackdrop) -> UIImage {
        let size = CGSize(width: 256, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let stops = [backdrop.top, backdrop.mid, backdrop.bottom].map { UIColor(Color(hex: $0)).cgColor }
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops as CFArray, locations: [0, 0.55, 1]) {
                cg.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: 0, y: size.height),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            let diameter = max(size.width, size.height)
            for blob in backdrop.blobs {
                let color = UIColor(Color(hex: blob.color))
                let center = CGPoint(x: size.width * blob.x, y: size.height * blob.y)
                let colors = [
                    color.withAlphaComponent(blob.opacity).cgColor,
                    color.withAlphaComponent(blob.opacity * 0.45).cgColor,
                    color.withAlphaComponent(0).cgColor
                ]
                if let radial = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.5, 1]) {
                    cg.drawRadialGradient(
                        radial,
                        startCenter: center,
                        startRadius: 0,
                        endCenter: center,
                        endRadius: diameter * blob.width,
                        options: []
                    )
                }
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
        modifier(CachedGlassHighlight(cornerRadius: cornerRadius))
    }
}

private struct CachedGlassHighlight: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(ThemeManager.self) private var themeManager

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { _ in
                Image(uiImage: GlassHighlightCache.shared.image(dark: themeManager.isDarkMode))
                    .resizable(resizingMode: .stretch)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .allowsHitTesting(false)
        }
    }
}
