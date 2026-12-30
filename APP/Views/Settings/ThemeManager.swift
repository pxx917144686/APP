import Combine
import Observation
import SwiftUI
import UIKit

struct Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 64
}

struct GlassSkin {
    let blur: CGFloat
    let saturation: CGFloat
    let material: UIBlurEffect.Style
    let fillTop: Color
    let fillBottom: Color
    let tintAlpha: Double
    let sheen: Double
    let specular: Double
    let shade: Double
    let rimTop: Double
    let rimMid: Double
    let rimBottom: Double
    let rimWidth: CGFloat
    let shadowOpacity: Double
    let shadowRadius: CGFloat
    let shadowY: CGFloat
    let innerGlow: Double

    static func neutral(dark: Bool) -> GlassSkin {
        dark
            ? GlassSkin(blur: 22, saturation: 1.35, material: .systemThinMaterial,
                        fillTop: .white.opacity(0.075), fillBottom: .white.opacity(0.038),
                        tintAlpha: 0.08, sheen: 0.14, specular: 0.08, shade: 0.24,
                        rimTop: 0.34, rimMid: 0.05, rimBottom: 0.17, rimWidth: 0.8,
                        shadowOpacity: 0.50, shadowRadius: 24, shadowY: 10, innerGlow: 0)
            : GlassSkin(blur: 38, saturation: 1.05, material: .systemThickMaterial,
                        fillTop: .white.opacity(0.44), fillBottom: .white.opacity(0.30),
                        tintAlpha: 0.10, sheen: 0.08, specular: 0.03, shade: 0.02,
                        rimTop: 0.30, rimMid: 0.04, rimBottom: 0.14, rimWidth: 0.7,
                        shadowOpacity: 0.07, shadowRadius: 24, shadowY: 8, innerGlow: 0)
    }
}

enum GlassStyle: String, CaseIterable, Identifiable {
    case frosted
    case glossy
    case water
    case clear
    case shiny

    var id: String { rawValue }

    var isClear: Bool { self == .clear }

    var usesSystemBase: Bool { self == .frosted }

    var usesSystemGlass: Bool { self == .clear || self == .frosted }

    var rimIntensity: Double {
        switch self {
        case .frosted: return 0.30
        case .glossy: return 0.85
        case .water: return 0.55
        case .clear: return 0.60
        case .shiny: return 0.95
        }
    }

    var rimWidth: CGFloat {
        switch self {
        case .frosted: return 0.7
        case .glossy: return 0.9
        case .water: return 0.8
        case .clear: return 0.7
        case .shiny: return 1.0
        }
    }

    var shadowOpacity: Double {
        switch self {
        case .frosted: return 0.10
        case .glossy: return 0.18
        case .water: return 0.14
        case .clear: return 0.08
        case .shiny: return 0.20
        }
    }

    var shadowRadius: CGFloat {
        switch self {
        case .frosted: return 22
        case .glossy: return 24
        case .water: return 22
        case .clear: return 18
        case .shiny: return 26
        }
    }

    var shadowOffsetY: CGFloat {
        switch self {
        case .frosted: return 8
        case .glossy: return 10
        case .water: return 9
        case .clear: return 7
        case .shiny: return 11
        }
    }

    func skin(dark: Bool) -> GlassSkin {
        switch self {
        case .frosted:
            return dark
                ? GlassSkin(blur: 40, saturation: 1.15, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.12), fillBottom: .white.opacity(0.07),
                            tintAlpha: 0.16, sheen: 0.22, specular: 0.14, shade: 0.20,
                            rimTop: 0.50, rimMid: 0.08, rimBottom: 0.26, rimWidth: 0.85,
                            shadowOpacity: 0.45, shadowRadius: 24, shadowY: 10, innerGlow: 0)
                : GlassSkin(blur: 48, saturation: 1.05, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.54), fillBottom: .white.opacity(0.38),
                            tintAlpha: 0.12, sheen: 0.14, specular: 0.10, shade: 0.02,
                            rimTop: 0.46, rimMid: 0.07, rimBottom: 0.22, rimWidth: 0.85,
                            shadowOpacity: 0.08, shadowRadius: 24, shadowY: 8, innerGlow: 0)
        case .glossy:
            return dark
                ? GlassSkin(blur: 22, saturation: 1.55, material: .systemMaterial,
                            fillTop: .white.opacity(0.11), fillBottom: .white.opacity(0.05),
                            tintAlpha: 0.10, sheen: 0.30, specular: 0.38, shade: 0.20,
                            rimTop: 0.60, rimMid: 0.09, rimBottom: 0.30, rimWidth: 1.0,
                            shadowOpacity: 0.50, shadowRadius: 26, shadowY: 12, innerGlow: 0)
                : GlassSkin(blur: 38, saturation: 1.08, material: .systemUltraThinMaterial,
                            fillTop: .white.opacity(0.48), fillBottom: .white.opacity(0.30),
                            tintAlpha: 0.10, sheen: 0.18, specular: 0.12, shade: 0.02,
                            rimTop: 0.52, rimMid: 0.08, rimBottom: 0.26, rimWidth: 1.0,
                            shadowOpacity: 0.10, shadowRadius: 24, shadowY: 10, innerGlow: 0)
        case .water:
            return dark
                ? GlassSkin(blur: 24, saturation: 1.50, material: .systemThinMaterial,
                            fillTop: .white.opacity(0.070), fillBottom: .white.opacity(0.034),
                            tintAlpha: 0.10, sheen: 0.16, specular: 0.10, shade: 0.26,
                            rimTop: 0.34, rimMid: 0.05, rimBottom: 0.18, rimWidth: 0.8,
                            shadowOpacity: 0.50, shadowRadius: 24, shadowY: 10, innerGlow: 0.45)
                : GlassSkin(blur: 40, saturation: 1.10, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.42), fillBottom: .white.opacity(0.26),
                            tintAlpha: 0.10, sheen: 0.08, specular: 0.02, shade: 0.02,
                            rimTop: 0.30, rimMid: 0.05, rimBottom: 0.14, rimWidth: 0.8,
                            shadowOpacity: 0.07, shadowRadius: 24, shadowY: 9, innerGlow: 0.22)
        case .clear:
            return dark
                ? GlassSkin(blur: 24, saturation: 1.35, material: .systemUltraThinMaterial,
                            fillTop: .white.opacity(0.11), fillBottom: Color(hex: "#0E2433").opacity(0.40),
                            tintAlpha: 0.04, sheen: 0.20, specular: 0.16, shade: 0.22,
                            rimTop: 0.64, rimMid: 0.09, rimBottom: 0.32, rimWidth: 1.0,
                            shadowOpacity: 0.50, shadowRadius: 24, shadowY: 10, innerGlow: 0.12)
                : GlassSkin(blur: 40, saturation: 1.05, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.36), fillBottom: Color(hex: "#D9E6EE").opacity(0.16),
                            tintAlpha: 0.04, sheen: 0.14, specular: 0.10, shade: 0.02,
                            rimTop: 0.54, rimMid: 0.08, rimBottom: 0.28, rimWidth: 1.0,
                            shadowOpacity: 0.10, shadowRadius: 22, shadowY: 8, innerGlow: 0.08)
        case .shiny:
            return dark
                ? GlassSkin(blur: 18, saturation: 1.60, material: .systemMaterial,
                            fillTop: .white.opacity(0.15), fillBottom: .white.opacity(0.07),
                            tintAlpha: 0.12, sheen: 0.40, specular: 0.46, shade: 0.20,
                            rimTop: 0.70, rimMid: 0.10, rimBottom: 0.34, rimWidth: 1.0,
                            shadowOpacity: 0.55, shadowRadius: 28, shadowY: 12, innerGlow: 0)
                : GlassSkin(blur: 32, saturation: 1.12, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.60), fillBottom: .white.opacity(0.36),
                            tintAlpha: 0.12, sheen: 0.26, specular: 0.16, shade: 0.02,
                            rimTop: 0.62, rimMid: 0.09, rimBottom: 0.30, rimWidth: 1.0,
                            shadowOpacity: 0.12, shadowRadius: 26, shadowY: 11, innerGlow: 0)
        }
    }

    func backdropOpacity(dark: Bool) -> Double {
        switch self {
        case .frosted: return dark ? 0.22 : 0.10
        case .glossy: return dark ? 0.42 : 0.12
        case .water: return dark ? 0.36 : 0.11
        case .clear: return dark ? 0.38 : 0.12
        case .shiny: return dark ? 0.50 : 0.16
        }
    }

    func backdropSheen(dark: Bool) -> Double {
        switch self {
        case .glossy: return dark ? 0.10 : 0.06
        case .clear: return dark ? 0.06 : 0.05
        case .frosted: return dark ? 0.04 : 0.05
        case .water: return dark ? 0.06 : 0.06
        case .shiny: return dark ? 0.14 : 0.08
        }
    }

    @available(iOS 26.0, *)
    func nativeGlass(tint: Color?, interactive: Bool) -> Glass {
        let base: Glass
        switch self {
        case .clear, .glossy, .water, .shiny: base = .clear
        case .frosted: base = .regular
        }
        return base.tint(tint).interactive(interactive)
    }
}

private struct LightRGB {
    var r: Double
    var g: Double
    var b: Double
}

private enum LightTone {
    case background
    case surface
    case fill
    case text
    case secondaryText
    case border
    case accent
    case semantic
    case blob
}

private func lightRGB(_ hex: String) -> LightRGB {
    let digits = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var value: UInt64 = 0
    Scanner(string: digits).scanHexInt64(&value)
    switch digits.count {
    case 8:
        return LightRGB(r: Double((value >> 16) & 0xFF) / 255,
                        g: Double((value >> 8) & 0xFF) / 255,
                        b: Double(value & 0xFF) / 255)
    case 3:
        return LightRGB(r: Double((value >> 8) & 0xF) / 15,
                        g: Double((value >> 4) & 0xF) / 15,
                        b: Double(value & 0xF) / 15)
    default:
        return LightRGB(r: Double((value >> 16) & 0xFF) / 255,
                        g: Double((value >> 8) & 0xFF) / 255,
                        b: Double(value & 0xFF) / 255)
    }
}

private func lightHex(_ color: LightRGB) -> String {
    let r = Int((min(max(color.r, 0), 1) * 255).rounded())
    let g = Int((min(max(color.g, 0), 1) * 255).rounded())
    let b = Int((min(max(color.b, 0), 1) * 255).rounded())
    return String(format: "#%02X%02X%02X", r, g, b)
}

private func lightHSB(_ color: LightRGB) -> (h: Double, s: Double, v: Double) {
    let maxValue = max(color.r, color.g, color.b)
    let minValue = min(color.r, color.g, color.b)
    let delta = maxValue - minValue
    var hue = 0.0
    if delta > 0 {
        if maxValue == color.r {
            hue = ((color.g - color.b) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxValue == color.g {
            hue = (color.b - color.r) / delta + 2
        } else {
            hue = (color.r - color.g) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
    }
    let saturation = maxValue <= 0 ? 0 : delta / maxValue
    return (hue, saturation, maxValue)
}

private func lightRGB(hsb hue: Double, _ saturation: Double, _ brightness: Double) -> LightRGB {
    let h = (hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
    let sector = h * 6
    let c = brightness * saturation
    let x = c * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
    let m = brightness - c
    let base: (Double, Double, Double)
    switch Int(floor(sector)) % 6 {
    case 0: base = (c, x, 0)
    case 1: base = (x, c, 0)
    case 2: base = (0, c, x)
    case 3: base = (0, x, c)
    case 4: base = (x, 0, c)
    default: base = (c, 0, x)
    }
    return LightRGB(r: base.0 + m, g: base.1 + m, b: base.2 + m)
}

private func polishedLightHex(_ hex: String, tone: LightTone) -> String {
    var color = lightRGB(hex)
    var (hue, saturation, brightness) = lightHSB(color)
    var newSaturation = saturation
    var newBrightness = brightness
    switch tone {
    case .background:
        newSaturation = min(saturation * 0.35, 0.22)
        newBrightness = min(max(brightness, 0.945), 0.975)
    case .surface:
        newSaturation = min(saturation * 0.20, 0.08)
        newBrightness = max(brightness, 0.985)
    case .fill:
        newSaturation = min(saturation * 0.42, 0.26)
        newBrightness = min(max(brightness, 0.885), 0.925)
    case .text:
        newSaturation = min(saturation * 0.70, 0.42)
        newBrightness = min(brightness, 0.24)
    case .secondaryText:
        newSaturation = min(saturation * 0.55, 0.32)
        newBrightness = min(brightness, 0.47)
    case .border:
        newSaturation = min(saturation * 0.50, 0.30)
        newBrightness = min(max(brightness, 0.68), 0.86)
    case .accent:
        if brightness > 0.68 {
            newBrightness = 0.62
        } else {
            newBrightness = max(brightness, 0.45)
        }
        if saturation < 0.48 {
            newSaturation = min(0.72, saturation + 0.24)
        }
    case .semantic:
        if brightness > 0.66 { newBrightness = 0.58 }
        if saturation < 0.45 { newSaturation = min(0.78, saturation + 0.20) }
    case .blob:
        newSaturation = min(saturation * 0.50, 0.35)
        newBrightness = max(brightness, 0.93)
    }
    color = lightRGB(hsb: hue, newSaturation, newBrightness)
    return lightHex(color)
}

struct ThemeBackdrop {
    struct Blob {
        let color: String
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let opacity: Double
    }

    let top: String
    let mid: String
    let bottom: String
    let blobs: [Blob]
    let border: String
    var cardOpacity: Double = 0.42

    var signature: String {
        let blobKey = blobs
            .map { "\($0.color)-\($0.x)-\($0.y)-\($0.width)-\($0.opacity)" }
            .joined(separator: "|")
        return "\(top)-\(mid)-\(bottom)-\(border)-\(cardOpacity)-\(blobKey)"
    }

    func polishedForLight() -> ThemeBackdrop {
        ThemeBackdrop(
            top: polishedLightHex(top, tone: .background),
            mid: polishedLightHex(mid, tone: .background),
            bottom: polishedLightHex(bottom, tone: .fill),
            blobs: blobs.map {
                Blob(
                    color: polishedLightHex($0.color, tone: .blob),
                    x: $0.x,
                    y: $0.y,
                    width: $0.width,
                    opacity: min(0.46, $0.opacity * 0.72)
                )
            },
            border: polishedLightHex(border, tone: .border),
            cardOpacity: 0.55
        )
    }
}

struct ColorPreset: Identifiable {
    struct Palette {
        let background: String
        let surface: String
        let fill: String
        let accent: String
        var text: String? = nil
        var textSecondary: String? = nil
        var border: String? = nil
        var success: String? = nil
        var warning: String? = nil
        var danger: String? = nil
    }

    enum Group: String, CaseIterable {
        case glass
        case classic
        case colorful
    }

    let id: String
    let name: String
    var titleKey: String? = nil
    var subtitleKey: String? = nil
    var glass: GlassStyle? = nil
    var isGlassPreset: Bool = false
    var number: Int? = nil
    let light: Palette
    let dark: Palette
    var lightBackdrop: ThemeBackdrop? = nil
    var darkBackdrop: ThemeBackdrop? = nil

    var displayName: String {
        return titleKey.map { $0.localized } ?? name
    }

    var subtitle: String {
        guard let subtitleKey else { return "" }
        return subtitleKey.localized
    }

    var group: Group {
        (glass == nil && !isGlassPreset) ? (Self.classicIDs.contains(id) ? .classic : .colorful) : .glass
    }

    private static let classicIDs: Set<String> = [
        "catppuccin-macchiato", "catppuccin-mocha", "nord", "dracula", "solarized",
        "github", "material", "shaded-purple", "amoled", "chrome"
    ]

    func palette(isDark: Bool) -> Palette {
        isDark ? dark : light.lightPolished()
    }

    func backdrop(isDark: Bool) -> ThemeBackdrop? {
        if isDark {
            return darkBackdrop ?? generatedBackdrop(dark: true)
        }
        if let lightBackdrop {
            return lightBackdrop.polishedForLight()
        }
        return generatedBackdrop(dark: false)
    }

    private func generatedBackdrop(dark: Bool) -> ThemeBackdrop {
        let p = palette(isDark: dark)
        let blobColor = p.accent
        let surfaceColor = p.surface
        return ThemeBackdrop(
            top: p.background,
            mid: p.surface,
            bottom: p.fill,
            blobs: [
                .init(color: surfaceColor, x: 0.74, y: 0.24, width: 0.58, opacity: dark ? 0.42 : 0.46),
                .init(color: blobColor, x: 0.26, y: 0.76, width: 0.88, opacity: dark ? 0.26 : 0.24)
            ],
            border: dark ? p.accent : polishedLightHex(p.accent, tone: .border),
            cardOpacity: dark ? 0.42 : 0.55
        )
    }

    static let all: [ColorPreset] = [
        ColorPreset(id: "catppuccin-macchiato",
                    name: "Macchiato",
                    titleKey: "theme_preset_macchiato",
                    subtitleKey: "theme_preset_catppuccin_macchiato_sub",
                    number: 1,
                    light: Palette(background: "#C2C3C8", surface: "#E3E4E6", fill: "#C8C9CD", accent: "#989EB8",
                                   text: "#3B3C46", textSecondary: "#6E7080", border: "#B9BAC0",
                                   success: "#40A02B", warning: "#DF8E1D", danger: "#D20F39"),
                    dark: Palette(background: "#141520", surface: "#242630", fill: "#191A21", accent: "#D5DCF7",
                                  text: "#CAD3F5", textSecondary: "#A5ADCB", border: "#494D64",
                                  success: "#A6DA95", warning: "#EED49F", danger: "#ED8796"),
                    lightBackdrop: ThemeBackdrop(top: "#C2C3C8", mid: "#C2C3C8", bottom: "#BEBFC2",
                                                 blobs: [
                                                     .init(color: "#F2F4FC", x: 0.75, y: 0.20, width: 0.55, opacity: 0.60),
                                                     .init(color: "#EAEDFB", x: 0.25, y: 0.75, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#D4D5D8"),
                    darkBackdrop: ThemeBackdrop(top: "#141520", mid: "#141520", bottom: "#0D0E15",
                                                blobs: [
                                                    .init(color: "#83899F", x: 0.75, y: 0.20, width: 0.55, opacity: 0.40),
                                                    .init(color: "#8D94AC", x: 0.25, y: 0.75, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#66676E")),

        ColorPreset(id: "nord",
                    name: "Nord",
                    titleKey: "theme_preset_nord",
                    subtitleKey: "theme_preset_nord_sub",
                    number: 3,
                    light: Palette(background: "#DDE7F0", surface: "#F4F8FC", fill: "#C2D3E4", accent: "#3B6EA8"),
                    dark: Palette(background: "#222C3B", surface: "#334156", fill: "#465873", accent: "#7FC8DE",
                                  text: "#ECEFF4", textSecondary: "#C0CBD8", border: "#4C566A",
                                  success: "#A3BE8C", warning: "#EBCB8B", danger: "#BF616A")),
        ColorPreset(id: "dracula",
                    name: "Dracula",
                    titleKey: "theme_preset_dracula",
                    subtitleKey: "theme_preset_dracula_sub",
                    number: 4,
                    light: Palette(background: "#F6E8F7", surface: "#FDF6FD", fill: "#E8C9EA", accent: "#A426A8"),
                    dark: Palette(background: "#241A2B", surface: "#3A2A45", fill: "#4E395C", accent: "#FF79E6",
                                  text: "#F8F8F2", textSecondary: "#9DA5C4", border: "#44475A",
                                  success: "#50FA7B", warning: "#FFB86C", danger: "#FF5555")),
        ColorPreset(id: "github",
                    name: "GitHub",
                    titleKey: "theme_preset_github",
                    subtitleKey: "theme_preset_github_sub",
                    number: 6,
                    light: Palette(background: "#F0F3F8", surface: "#FFFFFF", fill: "#DDE4EE", accent: "#0B57D0",
                                   text: "#1F2328", textSecondary: "#59636E", border: "#D1D9E0",
                                   success: "#1A7F37", warning: "#9A6700", danger: "#CF222E"),
                    dark: Palette(background: "#0B1220", surface: "#172338", fill: "#223451", accent: "#79B8FF",
                                  text: "#E6EDF3", textSecondary: "#9198A1", border: "#3D444D",
                                  success: "#3FB950", warning: "#D29922", danger: "#F85149")),
        ColorPreset(id: "amoled",
                    name: "Black Hole",
                    titleKey: "theme_preset_black_hole",
                    subtitleKey: "theme_preset_amoled_sub",
                    number: 9,
                    light: Palette(background: "#F0F0F0", surface: "#FFFFFF", fill: "#DADADA", accent: "#E07B00"),
                    dark: Palette(background: "#000000", surface: "#141414", fill: "#242424", accent: "#FFB020")),
        ColorPreset(id: "ocean",
                    name: "Ocean",
                    titleKey: "theme_preset_ocean",
                    subtitleKey: "theme_preset_ocean_sub",
                    number: 11,
                    light: Palette(background: "#D6ECFA", surface: "#F1F9FF", fill: "#B4D9F2", accent: "#0066B8"),
                    dark: Palette(background: "#062338", surface: "#0E3A58", fill: "#175176", accent: "#4DD8FF")),
        ColorPreset(id: "sunset",
                    name: "Sunset",
                    titleKey: "theme_preset_sunset",
                    subtitleKey: "theme_preset_sunset_sub",
                    number: 12,
                    light: Palette(background: "#FFE3D0", surface: "#FFF6ED", fill: "#FFC9A8", accent: "#D9480F"),
                    dark: Palette(background: "#2B120A", surface: "#452014", fill: "#5E2E1D", accent: "#FF9E5E")),
        ColorPreset(id: "sakura",
                    name: "Sakura",
                    titleKey: "theme_preset_sakura",
                    subtitleKey: "theme_preset_sakura_sub",
                    number: 14,
                    light: Palette(background: "#FCDDE8", surface: "#FFF4F8", fill: "#F5BED1", accent: "#C8326B"),
                    dark: Palette(background: "#2A0E1A", surface: "#45182A", fill: "#5E2238", accent: "#FF8FC0")),
        ColorPreset(id: "cyber",
                    name: "Cyber",
                    titleKey: "theme_preset_cyber",
                    subtitleKey: "theme_preset_cyber_sub",
                    number: 15,
                    light: Palette(background: "#E9DCFA", surface: "#F8F2FF", fill: "#D2B9F3", accent: "#6D28D9"),
                    dark: Palette(background: "#160A2B", surface: "#271245", fill: "#381C61", accent: "#C08CFF")),
        ColorPreset(id: "mint",
                    name: "Mint",
                    titleKey: "theme_preset_mint",
                    subtitleKey: "theme_preset_mint_sub",
                    number: 17,
                    light: Palette(background: "#D3F5EA", surface: "#F1FDF8", fill: "#AEE6D5", accent: "#008573"),
                    dark: Palette(background: "#06241E", surface: "#0D3C32", fill: "#155548", accent: "#5FE8CE")),
        ColorPreset(id: "midnight",
                    name: "Midnight",
                    titleKey: "theme_preset_midnight",
                    subtitleKey: "theme_preset_midnight_sub",
                    number: 29,
                    light: Palette(background: "#DBE3F7", surface: "#F4F7FE", fill: "#BAC9EC", accent: "#1E3FA8"),
                    dark: Palette(background: "#080D1E", surface: "#111B36", fill: "#1C2A4D", accent: "#7CA8FF")),
        ColorPreset(id: "catppuccin-mocha",
                    name: "Mocha", titleKey: "theme_preset_mocha", subtitleKey: "theme_preset_catppuccin_mocha_sub", number: 2,
                    light: Palette(background: "#E8E4F2", surface: "#F7F4FC", fill: "#D2C9E8", accent: "#7B4FD1",
                                   text: "#4C4F69", textSecondary: "#6C6F85", border: "#BCC0CE",
                                   success: "#40A02B", warning: "#DF8E1D", danger: "#D20F39"),
                    dark: Palette(background: "#181426", surface: "#27213A", fill: "#38304E", accent: "#C6A8FF",
                                  text: "#CDD6F4", textSecondary: "#A6ADC8", border: "#45475A",
                                  success: "#A6E3A1", warning: "#F9E2AF", danger: "#F38BA8")),
        ColorPreset(id: "solarized",
                    name: "Solarized", titleKey: "theme_preset_solarized", subtitleKey: "theme_preset_solarized_sub", number: 5,
                    light: Palette(background: "#F7EBCC", surface: "#FFF8E4", fill: "#EDE0BC", accent: "#B8860B",
                                   text: "#657B83", textSecondary: "#93A1A1", border: "#D8CBA6",
                                   success: "#859900", warning: "#B58900", danger: "#DC322F"),
                    dark: Palette(background: "#042C33", surface: "#0B404A", fill: "#145762", accent: "#2AD4C4",
                                  text: "#93A1A1", textSecondary: "#6F8285", border: "#2A5A63",
                                  success: "#859900", warning: "#B58900", danger: "#DC322F")),
        ColorPreset(id: "material",
                    name: "Material Dark", titleKey: "theme_preset_material", subtitleKey: "theme_preset_material_sub", number: 7,
                    light: Palette(background: "#EDE8F7", surface: "#FBF8FE", fill: "#D8CBEF", accent: "#5B3FA8"),
                    dark: Palette(background: "#201B2E", surface: "#332C47", fill: "#47405F", accent: "#D0B4FF")),
        ColorPreset(id: "shaded-purple",
                    name: "Shaded Purple", titleKey: "theme_preset_shaded_purple", subtitleKey: "theme_preset_shaded_purple_sub", number: 8,
                    light: Palette(background: "#E4DEEB", surface: "#F3F0F6", fill: "#EBE1EF", accent: "#765686"),
                    dark: Palette(background: "#574B66", surface: "#6C5674", fill: "#5F4D6B", accent: "#B18EC1")),
        ColorPreset(id: "chrome",
                    name: "Chrome", titleKey: "theme_preset_chrome", subtitleKey: "theme_preset_chrome_sub", number: 10,
                    light: Palette(background: "#E8F0FE", surface: "#FFFFFF", fill: "#CFE0FA", accent: "#1060C9"),
                    dark: Palette(background: "#131A24", surface: "#1F2A38", fill: "#2D3B4D", accent: "#8CC4FF")),
        ColorPreset(id: "forest",
                    name: "Forest", titleKey: "theme_preset_forest", subtitleKey: "theme_preset_forest_sub", number: 13,
                    light: Palette(background: "#E3EFE3", surface: "#F5FAF5", fill: "#C6DFC6", accent: "#2E7D32"),
                    dark: Palette(background: "#0E1F14", surface: "#17301F", fill: "#22452C", accent: "#7BD88F")),
        ColorPreset(id: "coffee",
                    name: "Coffee", titleKey: "theme_preset_coffee", subtitleKey: "theme_preset_coffee_sub", number: 16,
                    light: Palette(background: "#EFE6DC", surface: "#FBF6F0", fill: "#DAC9B6", accent: "#6F4E37"),
                    dark: Palette(background: "#231A13", surface: "#352718", fill: "#4A3623", accent: "#D2A679")),
        ColorPreset(id: "aurora",
                    name: "Aurora", titleKey: "theme_preset_aurora", subtitleKey: "theme_preset_aurora_sub", number: 19,
                    light: Palette(background: "#E4EAF7", surface: "#F6F8FD", fill: "#C6D4F0", accent: "#5B4FC7"),
                    dark: Palette(background: "#101A2E", surface: "#1B2B47", fill: "#274064", accent: "#8BE0D0")),
        ColorPreset(id: "graphite",
                    name: "Graphite", titleKey: "theme_preset_graphite", subtitleKey: "theme_preset_graphite_sub", number: 20,
                    light: Palette(background: "#E8E9EB", surface: "#F8F9FA", fill: "#D2D4D8", accent: "#42474D"),
                    dark: Palette(background: "#16181B", surface: "#22252A", fill: "#30343B", accent: "#AAB2BD")),
        ColorPreset(id: "neon",
                    name: "Neon", titleKey: "theme_preset_neon", subtitleKey: "theme_preset_neon_sub", number: 21,
                    light: Palette(background: "#F0E9F7", surface: "#FBF7FE", fill: "#DAC7F0", accent: "#B026FF"),
                    dark: Palette(background: "#160D24", surface: "#26143D", fill: "#3A1D5C", accent: "#00F0FF")),
        ColorPreset(id: "vaporwave",
                    name: "Vaporwave", titleKey: "theme_preset_vaporwave", subtitleKey: "theme_preset_vaporwave_sub", number: 22,
                    light: Palette(background: "#F3E8F5", surface: "#FDF6FE", fill: "#E3C9EA", accent: "#C042A8"),
                    dark: Palette(background: "#1E1030", surface: "#301A4A", fill: "#472668", accent: "#FF71CE")),
        ColorPreset(id: "retro",
                    name: "Retro", titleKey: "theme_preset_retro", subtitleKey: "theme_preset_retro_sub", number: 23,
                    light: Palette(background: "#F2EADA", surface: "#FBF7EF", fill: "#DFD1B8", accent: "#A66A2E"),
                    dark: Palette(background: "#241E16", surface: "#362C20", fill: "#4C3D2C", accent: "#E8B874")),
        ColorPreset(id: "matrix",
                    name: "Matrix", titleKey: "theme_preset_matrix", subtitleKey: "theme_preset_matrix_sub", number: 24,
                    light: Palette(background: "#E4EFE4", surface: "#F6FBF6", fill: "#C8E2C8", accent: "#1B7A2E"),
                    dark: Palette(background: "#051008", surface: "#0C1F12", fill: "#12331C", accent: "#4AF626")),
        ColorPreset(id: "lava",
                    name: "Lava", titleKey: "theme_preset_lava", subtitleKey: "theme_preset_lava_sub", number: 25,
                    light: Palette(background: "#F8EAE4", surface: "#FEF7F3", fill: "#EDD0C2", accent: "#C23B22"),
                    dark: Palette(background: "#24100A", surface: "#3A1A10", fill: "#54281A", accent: "#FF6B35")),
        ColorPreset(id: "ice",
                    name: "Ice", titleKey: "theme_preset_ice", subtitleKey: "theme_preset_ice_sub", number: 26,
                    light: Palette(background: "#E6F4F8", surface: "#F7FCFE", fill: "#C8E5EF", accent: "#1B8AA8"),
                    dark: Palette(background: "#0A1E26", surface: "#123039", fill: "#1B4652", accent: "#7FEAFF")),
        ColorPreset(id: "lavender",
                    name: "Lavender", titleKey: "theme_preset_lavender", subtitleKey: "theme_preset_lavender_sub", number: 27,
                    light: Palette(background: "#EFEAF7", surface: "#F9F6FD", fill: "#D9CEEF", accent: "#7B5BB5"),
                    dark: Palette(background: "#1D162B", surface: "#2E2342", fill: "#423259", accent: "#C0A3F5")),
        ColorPreset(id: "rosegold",
                    name: "Rose Gold", titleKey: "theme_preset_rose_gold", subtitleKey: "theme_preset_rosegold_sub", number: 28,
                    light: Palette(background: "#F8EAE9", surface: "#FEF7F6", fill: "#EED3CF", accent: "#B76E62"),
                    dark: Palette(background: "#261917", surface: "#3A2724", fill: "#4F3732", accent: "#E8A79B")),
        ColorPreset(id: "emerald",
                    name: "Emerald", titleKey: "theme_preset_emerald", subtitleKey: "theme_preset_emerald_sub", number: 30,
                    light: Palette(background: "#E2F2EA", surface: "#F5FBF8", fill: "#C4E4D3", accent: "#1E8A5A"),
                    dark: Palette(background: "#0C2018", surface: "#143526", fill: "#1D4C36", accent: "#5FE0A0")),
        ColorPreset(id: "candy",
                    name: "Candy", titleKey: "theme_preset_candy", subtitleKey: "theme_preset_candy_sub", number: 31,
                    light: Palette(background: "#FBE9F0", surface: "#FEF6F9", fill: "#F2CEDD", accent: "#E0559B"),
                    dark: Palette(background: "#2A1320", surface: "#3F1E31", fill: "#592B46", accent: "#FF8CC6")),
        ColorPreset(id: "paper",
                    name: "Paper", titleKey: "theme_preset_paper", subtitleKey: "theme_preset_paper_sub", number: 32,
                    light: Palette(background: "#F5F2EB", surface: "#FDFCF8", fill: "#E5DFD1", accent: "#6B6455"),
                    dark: Palette(background: "#1E1D19", surface: "#2B2A24", fill: "#3B3930", accent: "#C9C0A8")),
        ColorPreset(id: "beach-blue",
                    name: "Beach Blue", titleKey: "theme_preset_beach_blue", subtitleKey: "theme_preset_beach_blue_sub", number: 33,
                    light: Palette(background: "#E3F2F8", surface: "#F6FCFE", fill: "#C4E3F0", accent: "#1E86B8"),
                    dark: Palette(background: "#0B1F2A", surface: "#123542", fill: "#1B4C5E", accent: "#7FD8F5")),
        ColorPreset(id: "winter-snow",
                    name: "Winter Snow", titleKey: "theme_preset_winter_snow", subtitleKey: "theme_preset_winter_snow_sub", number: 34,
                    light: Palette(background: "#EEF3F7", surface: "#FBFCFE", fill: "#D8E3EC", accent: "#5A7086"),
                    dark: Palette(background: "#161E26", surface: "#23303C", fill: "#324351", accent: "#B8D2E8")),
        ColorPreset(id: "thassos-sea",
                    name: "Thassos Sea", titleKey: "theme_preset_thassos_sea", subtitleKey: "theme_preset_thassos_sea_sub", number: 35,
                    light: Palette(background: "#E1F1F2", surface: "#F6FCFC", fill: "#C2E3E6", accent: "#1C8A96"),
                    dark: Palette(background: "#082024", surface: "#10363C", fill: "#1A5058", accent: "#7FE3EA")),
        ColorPreset(id: "minimalist-forest",
                    name: "Minimalist Forest", titleKey: "theme_preset_minimalist_forest", subtitleKey: "theme_preset_minimalist_forest_sub", number: 36,
                    light: Palette(background: "#E8EEE6", surface: "#F8FAF7", fill: "#D0DCCB", accent: "#4A7A3D"),
                    dark: Palette(background: "#141C13", surface: "#202C1E", fill: "#2E4028", accent: "#9ACF82")),
        ColorPreset(id: "green-peaceful",
                    name: "Green Peaceful", titleKey: "theme_preset_green_peaceful", subtitleKey: "theme_preset_green_peaceful_sub", number: 37,
                    light: Palette(background: "#E6F0E4", surface: "#F7FBF6", fill: "#CBE2C6", accent: "#3A8A32"),
                    dark: Palette(background: "#101E10", surface: "#1B301B", fill: "#274527", accent: "#8EDD80")),
        ColorPreset(id: "relaxing-night",
                    name: "Relaxing Night", titleKey: "theme_preset_relaxing_night", subtitleKey: "theme_preset_relaxing_night_sub", number: 38,
                    light: Palette(background: "#E6E9F2", surface: "#F7F8FC", fill: "#CBD1E6", accent: "#3F4A80"),
                    dark: Palette(background: "#0B1024", surface: "#151C38", fill: "#202A4D", accent: "#8FA8F0")),
        ColorPreset(id: "color-fusion",
                    name: "Color Fusion", titleKey: "theme_preset_color_fusion", subtitleKey: "theme_preset_color_fusion_sub", number: 39,
                    light: Palette(background: "#F0E8F6", surface: "#FAF6FD", fill: "#DBC9EF", accent: "#8A3FC7"),
                    dark: Palette(background: "#1C1030", surface: "#2C1B47", fill: "#402962", accent: "#C77FFF")),
        ColorPreset(id: "forest-environment",
                    name: "Forest Environment", titleKey: "theme_preset_forest_environment", subtitleKey: "theme_preset_forest_environment_sub", number: 40,
                    light: Palette(background: "#E7EEE0", surface: "#F7FAF3", fill: "#CFDDC0", accent: "#5A7A32"),
                    dark: Palette(background: "#121A0E", surface: "#1E2B17", fill: "#2B3E20", accent: "#A8D46E")),
        ColorPreset(id: "lavender-blossom",
                    name: "Lavender Blossom", titleKey: "theme_preset_lavender_blossom", subtitleKey: "theme_preset_lavender_blossom_sub", number: 42,
                    light: Palette(background: "#F0EAF8", surface: "#FAF7FE", fill: "#DBCFF0", accent: "#9060C8"),
                    dark: Palette(background: "#1E1630", surface: "#2F2347", fill: "#443260", accent: "#C9A6F0")),
        ColorPreset(id: "spring-flowers",
                    name: "春日花开", titleKey: "theme_preset_spring-flowers",
                    light: Palette(background: "#FBE9EE", surface: "#FEF6F8", fill: "#F2CFDA", accent: "#D65B85"),
                    dark: Palette(background: "#26161D", surface: "#3B2430", fill: "#543343", accent: "#F092B5"),
                    lightBackdrop: ThemeBackdrop(top: "#FBE9EE", mid: "#FEF6F8", bottom: "#F2CFDA", blobs: [.init(color: "#D65B85", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FEF6F8", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#D65B85"),
                    darkBackdrop: ThemeBackdrop(top: "#26161D", mid: "#3B2430", bottom: "#543343", blobs: [.init(color: "#F092B5", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#3B2430", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#F092B5")),
        ColorPreset(id: "cherry-blossom",
                    name: "樱花", titleKey: "theme_preset_cherry-blossom",
                    light: Palette(background: "#FBE8EC", surface: "#FEF5F7", fill: "#F2D0D9", accent: "#D96A8E"),
                    dark: Palette(background: "#29171F", surface: "#3E2531", fill: "#573444", accent: "#F4A0BC"),
                    lightBackdrop: ThemeBackdrop(top: "#FBE8EC", mid: "#FEF5F7", bottom: "#F2D0D9", blobs: [.init(color: "#D96A8E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FEF5F7", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#D96A8E"),
                    darkBackdrop: ThemeBackdrop(top: "#29171F", mid: "#3E2531", bottom: "#573444", blobs: [.init(color: "#F4A0BC", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#3E2531", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#F4A0BC")),
        ColorPreset(id: "black-white",
                    name: "黑白", titleKey: "theme_preset_black-white",
                    light: Palette(background: "#EFEFEF", surface: "#FFFFFF", fill: "#D8D8D8", accent: "#1A1A1A"),
                    dark: Palette(background: "#000000", surface: "#141414", fill: "#262626", accent: "#FFFFFF"),
                    lightBackdrop: ThemeBackdrop(top: "#EFEFEF", mid: "#FFFFFF", bottom: "#D8D8D8", blobs: [.init(color: "#1A1A1A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FFFFFF", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#1A1A1A"),
                    darkBackdrop: ThemeBackdrop(top: "#000000", mid: "#141414", bottom: "#262626", blobs: [.init(color: "#FFFFFF", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#141414", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#FFFFFF")),
        ColorPreset(id: "slate",
                    name: "石板灰", titleKey: "theme_preset_slate",
                    light: Palette(background: "#E4E9EC", surface: "#F6F9FA", fill: "#CBD5DA", accent: "#4A5D6A"),
                    dark: Palette(background: "#151D22", surface: "#212D34", fill: "#2E3E47", accent: "#9DB3C0"),
                    lightBackdrop: ThemeBackdrop(top: "#E4E9EC", mid: "#F6F9FA", bottom: "#CBD5DA", blobs: [.init(color: "#4A5D6A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F6F9FA", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#4A5D6A"),
                    darkBackdrop: ThemeBackdrop(top: "#151D22", mid: "#212D34", bottom: "#2E3E47", blobs: [.init(color: "#9DB3C0", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#212D34", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#9DB3C0")),
        ColorPreset(id: "gloss-dark",
                    name: "暗色光泽", titleKey: "theme_preset_gloss-dark",
                    light: Palette(background: "#E6E8EB", surface: "#F8F9FA", fill: "#D0D5DA", accent: "#3D4650"),
                    dark: Palette(background: "#12161A", surface: "#1E252B", fill: "#2B353D", accent: "#9AA7B2"),
                    lightBackdrop: ThemeBackdrop(top: "#E6E8EB", mid: "#F8F9FA", bottom: "#D0D5DA", blobs: [.init(color: "#3D4650", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F8F9FA", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#3D4650"),
                    darkBackdrop: ThemeBackdrop(top: "#12161A", mid: "#1E252B", bottom: "#2B353D", blobs: [.init(color: "#9AA7B2", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1E252B", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#9AA7B2")),
        ColorPreset(id: "void",
                    name: "虚空黑", titleKey: "theme_preset_void",
                    light: Palette(background: "#ECECEC", surface: "#FAFAFA", fill: "#D6D6D6", accent: "#2A2A2A"),
                    dark: Palette(background: "#000000", surface: "#0A0A0A", fill: "#181818", accent: "#E0E0E0"),
                    lightBackdrop: ThemeBackdrop(top: "#ECECEC", mid: "#FAFAFA", bottom: "#D6D6D6", blobs: [.init(color: "#2A2A2A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FAFAFA", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#2A2A2A"),
                    darkBackdrop: ThemeBackdrop(top: "#000000", mid: "#0A0A0A", bottom: "#181818", blobs: [.init(color: "#E0E0E0", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#0A0A0A", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#E0E0E0")),
        ColorPreset(id: "spring-forest",
                    name: "春日森林", titleKey: "theme_preset_spring-forest",
                    light: Palette(background: "#E5EEE2", surface: "#F6FAF4", fill: "#C8DEBF", accent: "#4B7E3A"),
                    dark: Palette(background: "#101C10", surface: "#1C2E1B", fill: "#294125", accent: "#93CE7E"),
                    lightBackdrop: ThemeBackdrop(top: "#E5EEE2", mid: "#F6FAF4", bottom: "#C8DEBF", blobs: [.init(color: "#4B7E3A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F6FAF4", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#4B7E3A"),
                    darkBackdrop: ThemeBackdrop(top: "#101C10", mid: "#1C2E1B", bottom: "#294125", blobs: [.init(color: "#93CE7E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1C2E1B", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#93CE7E")),
        ColorPreset(id: "carbon-black",
                    name: "碳纤维", titleKey: "theme_preset_carbon-black",
                    light: Palette(background: "#E5E7E9", surface: "#F7F8F9", fill: "#CDD1D5", accent: "#33393E"),
                    dark: Palette(background: "#0E1012", surface: "#191C1F", fill: "#262B30", accent: "#8E979E"),
                    lightBackdrop: ThemeBackdrop(top: "#E5E7E9", mid: "#F7F8F9", bottom: "#CDD1D5", blobs: [.init(color: "#33393E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F7F8F9", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#33393E"),
                    darkBackdrop: ThemeBackdrop(top: "#0E1012", mid: "#191C1F", bottom: "#262B30", blobs: [.init(color: "#8E979E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#191C1F", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#8E979E")),
        ColorPreset(id: "material-dark-grey",
                    name: "深灰材料", titleKey: "theme_preset_material-dark-grey",
                    light: Palette(background: "#E8EAEC", surface: "#F7F8F9", fill: "#D0D4D8", accent: "#455A64"),
                    dark: Palette(background: "#212121", surface: "#303030", fill: "#424242", accent: "#90A4AE"),
                    lightBackdrop: ThemeBackdrop(top: "#E8EAEC", mid: "#F7F8F9", bottom: "#D0D4D8", blobs: [.init(color: "#455A64", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F7F8F9", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#455A64"),
                    darkBackdrop: ThemeBackdrop(top: "#212121", mid: "#303030", bottom: "#424242", blobs: [.init(color: "#90A4AE", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#303030", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#90A4AE")),
        ColorPreset(id: "slinky",
                    name: "典雅", titleKey: "theme_preset_slinky",
                    light: Palette(background: "#EFEAE4", surface: "#F9F6F2", fill: "#DDD2C6", accent: "#7A6A58"),
                    dark: Palette(background: "#1C1815", surface: "#2A2420", fill: "#3C342D", accent: "#C4B19C"),
                    lightBackdrop: ThemeBackdrop(top: "#EFEAE4", mid: "#F9F6F2", bottom: "#DDD2C6", blobs: [.init(color: "#7A6A58", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F9F6F2", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#7A6A58"),
                    darkBackdrop: ThemeBackdrop(top: "#1C1815", mid: "#2A2420", bottom: "#3C342D", blobs: [.init(color: "#C4B19C", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#2A2420", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#C4B19C")),
        ColorPreset(id: "deep-dark",
                    name: "深黑", titleKey: "theme_preset_deep-dark",
                    light: Palette(background: "#E4E7EA", surface: "#F5F7F8", fill: "#CBD0D5", accent: "#2A4A7A"),
                    dark: Palette(background: "#0A0A0C", surface: "#151518", fill: "#222228", accent: "#5B9BFF"),
                    lightBackdrop: ThemeBackdrop(top: "#E4E7EA", mid: "#F5F7F8", bottom: "#CBD0D5", blobs: [.init(color: "#2A4A7A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F5F7F8", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#2A4A7A"),
                    darkBackdrop: ThemeBackdrop(top: "#0A0A0C", mid: "#151518", bottom: "#222228", blobs: [.init(color: "#5B9BFF", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#151518", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#5B9BFF")),
        ColorPreset(id: "aero-black",
                    name: "极致黑", titleKey: "theme_preset_aero-black",
                    light: Palette(background: "#EBEBEB", surface: "#FAFAFA", fill: "#D4D4D4", accent: "#2B2B2B"),
                    dark: Palette(background: "#030303", surface: "#0F0F0F", fill: "#1C1C1C", accent: "#D0D0D0"),
                    lightBackdrop: ThemeBackdrop(top: "#EBEBEB", mid: "#FAFAFA", bottom: "#D4D4D4", blobs: [.init(color: "#2B2B2B", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FAFAFA", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#2B2B2B"),
                    darkBackdrop: ThemeBackdrop(top: "#030303", mid: "#0F0F0F", bottom: "#1C1C1C", blobs: [.init(color: "#D0D0D0", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#0F0F0F", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#D0D0D0")),
        ColorPreset(id: "all-black",
                    name: "纯黑", titleKey: "theme_preset_all-black",
                    light: Palette(background: "#EDEDED", surface: "#FCFCFC", fill: "#D7D7D7", accent: "#111111"),
                    dark: Palette(background: "#000000", surface: "#050505", fill: "#121212", accent: "#F0F0F0"),
                    lightBackdrop: ThemeBackdrop(top: "#EDEDED", mid: "#FCFCFC", bottom: "#D7D7D7", blobs: [.init(color: "#111111", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FCFCFC", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#111111"),
                    darkBackdrop: ThemeBackdrop(top: "#000000", mid: "#050505", bottom: "#121212", blobs: [.init(color: "#F0F0F0", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#050505", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#F0F0F0")),
        ColorPreset(id: "chrome-dark",
                    name: "Chrome 暗黑", titleKey: "theme_preset_chrome-dark",
                    light: Palette(background: "#E6EAF0", surface: "#F7F9FC", fill: "#CDD6E2", accent: "#3C5A78"),
                    dark: Palette(background: "#0D1117", surface: "#171D26", fill: "#232C38", accent: "#8AB4F8"),
                    lightBackdrop: ThemeBackdrop(top: "#E6EAF0", mid: "#F7F9FC", bottom: "#CDD6E2", blobs: [.init(color: "#3C5A78", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F7F9FC", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#3C5A78"),
                    darkBackdrop: ThemeBackdrop(top: "#0D1117", mid: "#171D26", bottom: "#232C38", blobs: [.init(color: "#8AB4F8", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#171D26", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#8AB4F8")),
        ColorPreset(id: "blue-grey",
                    name: "蓝灰", titleKey: "theme_preset_blue-grey",
                    light: Palette(background: "#E4EAEE", surface: "#F6F9FA", fill: "#C9D6DE", accent: "#455A64"),
                    dark: Palette(background: "#121A20", surface: "#1D2930", fill: "#2A3B45", accent: "#90B0C0"),
                    lightBackdrop: ThemeBackdrop(top: "#E4EAEE", mid: "#F6F9FA", bottom: "#C9D6DE", blobs: [.init(color: "#455A64", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F6F9FA", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#455A64"),
                    darkBackdrop: ThemeBackdrop(top: "#121A20", mid: "#1D2930", bottom: "#2A3B45", blobs: [.init(color: "#90B0C0", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1D2930", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#90B0C0")),
        ColorPreset(id: "just-black",
                    name: "午夜黑", titleKey: "theme_preset_just-black",
                    light: Palette(background: "#EAEAEA", surface: "#F8F8F8", fill: "#D2D2D2", accent: "#1A1A1A"),
                    dark: Palette(background: "#050508", surface: "#101014", fill: "#1B1B22", accent: "#C8C8D8"),
                    lightBackdrop: ThemeBackdrop(top: "#EAEAEA", mid: "#F8F8F8", bottom: "#D2D2D2", blobs: [.init(color: "#1A1A1A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F8F8F8", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#1A1A1A"),
                    darkBackdrop: ThemeBackdrop(top: "#050508", mid: "#101014", bottom: "#1B1B22", blobs: [.init(color: "#C8C8D8", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#101014", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#C8C8D8")),
        ColorPreset(id: "morpheon-dark",
                    name: "极简暗", titleKey: "theme_preset_morpheon-dark",
                    light: Palette(background: "#E9E9EB", surface: "#F8F8F9", fill: "#D1D1D5", accent: "#3A3A40"),
                    dark: Palette(background: "#0C0C0E", surface: "#17171A", fill: "#242428", accent: "#A8A8B2"),
                    lightBackdrop: ThemeBackdrop(top: "#E9E9EB", mid: "#F8F8F9", bottom: "#D1D1D5", blobs: [.init(color: "#3A3A40", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F8F8F9", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#3A3A40"),
                    darkBackdrop: ThemeBackdrop(top: "#0C0C0E", mid: "#17171A", bottom: "#242428", blobs: [.init(color: "#A8A8B2", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#17171A", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#A8A8B2")),
        ColorPreset(id: "marguerite",
                    name: "雏菊", titleKey: "theme_preset_marguerite",
                    light: Palette(background: "#F7F3E6", surface: "#FDFBF3", fill: "#EDE3C4", accent: "#D9A627"),
                    dark: Palette(background: "#221E12", surface: "#342E1C", fill: "#483F28", accent: "#F0CE77"),
                    lightBackdrop: ThemeBackdrop(top: "#F7F3E6", mid: "#FDFBF3", bottom: "#EDE3C4", blobs: [.init(color: "#D9A627", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FDFBF3", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#D9A627"),
                    darkBackdrop: ThemeBackdrop(top: "#221E12", mid: "#342E1C", bottom: "#483F28", blobs: [.init(color: "#F0CE77", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#342E1C", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#F0CE77")),
        ColorPreset(id: "japanese-sakura",
                    name: "日式樱花", titleKey: "theme_preset_japanese-sakura",
                    light: Palette(background: "#FBEDEF", surface: "#FEF7F8", fill: "#F3D6DC", accent: "#D9667F"),
                    dark: Palette(background: "#2A1A1F", surface: "#402831", fill: "#593844", accent: "#F5A8BB"),
                    lightBackdrop: ThemeBackdrop(top: "#FBEDEF", mid: "#FEF7F8", bottom: "#F3D6DC", blobs: [.init(color: "#D9667F", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FEF7F8", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#D9667F"),
                    darkBackdrop: ThemeBackdrop(top: "#2A1A1F", mid: "#402831", bottom: "#593844", blobs: [.init(color: "#F5A8BB", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#402831", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#F5A8BB")),
        ColorPreset(id: "sakura-tree",
                    name: "樱花树", titleKey: "theme_preset_sakura-tree",
                    light: Palette(background: "#FAE9EE", surface: "#FEF5F8", fill: "#F0CFDA", accent: "#CC6B90"),
                    dark: Palette(background: "#25171E", surface: "#3A2530", fill: "#503542", accent: "#F0A0C0"),
                    lightBackdrop: ThemeBackdrop(top: "#FAE9EE", mid: "#FEF5F8", bottom: "#F0CFDA", blobs: [.init(color: "#CC6B90", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FEF5F8", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#CC6B90"),
                    darkBackdrop: ThemeBackdrop(top: "#25171E", mid: "#3A2530", bottom: "#503542", blobs: [.init(color: "#F0A0C0", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#3A2530", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#F0A0C0")),
        ColorPreset(id: "spring-bird",
                    name: "春鸟", titleKey: "theme_preset_spring-bird",
                    light: Palette(background: "#E9F3E8", surface: "#F7FCF6", fill: "#CDE3C9", accent: "#4E8A5C"),
                    dark: Palette(background: "#111E13", surface: "#1C3020", fill: "#28442D", accent: "#8FD69C"),
                    lightBackdrop: ThemeBackdrop(top: "#E9F3E8", mid: "#F7FCF6", bottom: "#CDE3C9", blobs: [.init(color: "#4E8A5C", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F7FCF6", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#4E8A5C"),
                    darkBackdrop: ThemeBackdrop(top: "#111E13", mid: "#1C3020", bottom: "#28442D", blobs: [.init(color: "#8FD69C", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1C3020", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#8FD69C")),
        ColorPreset(id: "beautiful-day",
                    name: "美好一天", titleKey: "theme_preset_beautiful-day",
                    light: Palette(background: "#E6F1DE", surface: "#F7FCF2", fill: "#C9E2B8", accent: "#5A9E3C"),
                    dark: Palette(background: "#12200E", surface: "#1E3317", fill: "#2C4922", accent: "#96D46B"),
                    lightBackdrop: ThemeBackdrop(top: "#E6F1DE", mid: "#F7FCF2", bottom: "#C9E2B8", blobs: [.init(color: "#5A9E3C", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F7FCF2", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#5A9E3C"),
                    darkBackdrop: ThemeBackdrop(top: "#12200E", mid: "#1E3317", bottom: "#2C4922", blobs: [.init(color: "#96D46B", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1E3317", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#96D46B")),
        ColorPreset(id: "texas-bluebonnet",
                    name: "德州蓝帽花", titleKey: "theme_preset_texas-bluebonnet",
                    light: Palette(background: "#E4EDF8", surface: "#F6FAFE", fill: "#C6D9F0", accent: "#3B62A8"),
                    dark: Palette(background: "#0D1A2C", surface: "#172A44", fill: "#233D5E", accent: "#7FA8E8"),
                    lightBackdrop: ThemeBackdrop(top: "#E4EDF8", mid: "#F6FAFE", bottom: "#C6D9F0", blobs: [.init(color: "#3B62A8", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F6FAFE", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#3B62A8"),
                    darkBackdrop: ThemeBackdrop(top: "#0D1A2C", mid: "#172A44", bottom: "#233D5E", blobs: [.init(color: "#7FA8E8", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#172A44", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#7FA8E8")),
        ColorPreset(id: "colorful-spring",
                    name: "缤纷春日", titleKey: "theme_preset_colorful-spring",
                    light: Palette(background: "#F5E9F2", surface: "#FDF7FB", fill: "#E8CFE4", accent: "#B04A9E"),
                    dark: Palette(background: "#20132A", surface: "#321F40", fill: "#472C57", accent: "#E085D0"),
                    lightBackdrop: ThemeBackdrop(top: "#F5E9F2", mid: "#FDF7FB", bottom: "#E8CFE4", blobs: [.init(color: "#B04A9E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FDF7FB", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#B04A9E"),
                    darkBackdrop: ThemeBackdrop(top: "#20132A", mid: "#321F40", bottom: "#472C57", blobs: [.init(color: "#E085D0", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#321F40", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#E085D0")),
        ColorPreset(id: "nature-spring",
                    name: "自然之春", titleKey: "theme_preset_nature-spring",
                    light: Palette(background: "#E8F0E2", surface: "#F7FBF4", fill: "#CCE0C1", accent: "#568C44"),
                    dark: Palette(background: "#131E0F", surface: "#203018", fill: "#2E4423", accent: "#92CC7B"),
                    lightBackdrop: ThemeBackdrop(top: "#E8F0E2", mid: "#F7FBF4", bottom: "#CCE0C1", blobs: [.init(color: "#568C44", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F7FBF4", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#568C44"),
                    darkBackdrop: ThemeBackdrop(top: "#131E0F", mid: "#203018", bottom: "#2E4423", blobs: [.init(color: "#92CC7B", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#203018", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#92CC7B")),
        ColorPreset(id: "leopard",
                    name: "豹纹", titleKey: "theme_preset_leopard",
                    light: Palette(background: "#F3E7D0", surface: "#FBF5E8", fill: "#E0C99E", accent: "#9A6B26"),
                    dark: Palette(background: "#241A0D", surface: "#382915", fill: "#4E3A1F", accent: "#D9A548"),
                    lightBackdrop: ThemeBackdrop(top: "#F3E7D0", mid: "#FBF5E8", bottom: "#E0C99E", blobs: [.init(color: "#9A6B26", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FBF5E8", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#9A6B26"),
                    darkBackdrop: ThemeBackdrop(top: "#241A0D", mid: "#382915", bottom: "#4E3A1F", blobs: [.init(color: "#D9A548", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#382915", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#D9A548")),
        ColorPreset(id: "frenchie",
                    name: "法斗", titleKey: "theme_preset_frenchie",
                    light: Palette(background: "#EFE9E1", surface: "#F9F6F1", fill: "#DACFBE", accent: "#8A7358"),
                    dark: Palette(background: "#1E1A16", surface: "#2E2822", fill: "#403830", accent: "#C0A583"),
                    lightBackdrop: ThemeBackdrop(top: "#EFE9E1", mid: "#F9F6F1", bottom: "#DACFBE", blobs: [.init(color: "#8A7358", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F9F6F1", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#8A7358"),
                    darkBackdrop: ThemeBackdrop(top: "#1E1A16", mid: "#2E2822", bottom: "#403830", blobs: [.init(color: "#C0A583", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#2E2822", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#C0A583")),
        ColorPreset(id: "horse",
                    name: "骏马", titleKey: "theme_preset_horse",
                    light: Palette(background: "#EDE6DC", surface: "#F9F5EF", fill: "#D8C9B5", accent: "#7A5E42"),
                    dark: Palette(background: "#201912", surface: "#32281E", fill: "#483A2C", accent: "#C0A075"),
                    lightBackdrop: ThemeBackdrop(top: "#EDE6DC", mid: "#F9F5EF", bottom: "#D8C9B5", blobs: [.init(color: "#7A5E42", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F9F5EF", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#7A5E42"),
                    darkBackdrop: ThemeBackdrop(top: "#201912", mid: "#32281E", bottom: "#483A2C", blobs: [.init(color: "#C0A075", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#32281E", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#C0A075")),
        ColorPreset(id: "wolf",
                    name: "狼", titleKey: "theme_preset_wolf",
                    light: Palette(background: "#E6E9EB", surface: "#F6F8F9", fill: "#CBD2D7", accent: "#54646F"),
                    dark: Palette(background: "#14191D", surface: "#202A30", fill: "#2E3C44", accent: "#9AAFB9"),
                    lightBackdrop: ThemeBackdrop(top: "#E6E9EB", mid: "#F6F8F9", bottom: "#CBD2D7", blobs: [.init(color: "#54646F", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F6F8F9", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#54646F"),
                    darkBackdrop: ThemeBackdrop(top: "#14191D", mid: "#202A30", bottom: "#2E3C44", blobs: [.init(color: "#9AAFB9", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#202A30", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#9AAFB9")),
        ColorPreset(id: "llamas",
                    name: "羊驼", titleKey: "theme_preset_llamas",
                    light: Palette(background: "#F2EBE0", surface: "#FBF7F0", fill: "#E0D2BC", accent: "#A07D52"),
                    dark: Palette(background: "#211B14", surface: "#332B20", fill: "#483C2C", accent: "#CFB183"),
                    lightBackdrop: ThemeBackdrop(top: "#F2EBE0", mid: "#FBF7F0", bottom: "#E0D2BC", blobs: [.init(color: "#A07D52", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FBF7F0", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#A07D52"),
                    darkBackdrop: ThemeBackdrop(top: "#211B14", mid: "#332B20", bottom: "#483C2C", blobs: [.init(color: "#CFB183", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#332B20", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#CFB183")),
        ColorPreset(id: "cow",
                    name: "奶牛", titleKey: "theme_preset_cow",
                    light: Palette(background: "#ECECEE", surface: "#FAFAFB", fill: "#D2D2D6", accent: "#2E2E33"),
                    dark: Palette(background: "#121214", surface: "#1D1D20", fill: "#29292E", accent: "#E8E8EC"),
                    lightBackdrop: ThemeBackdrop(top: "#ECECEE", mid: "#FAFAFB", bottom: "#D2D2D6", blobs: [.init(color: "#2E2E33", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FAFAFB", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#2E2E33"),
                    darkBackdrop: ThemeBackdrop(top: "#121214", mid: "#1D1D20", bottom: "#29292E", blobs: [.init(color: "#E8E8EC", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1D1D20", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#E8E8EC")),
        ColorPreset(id: "snake",
                    name: "蛇", titleKey: "theme_preset_snake",
                    light: Palette(background: "#E7EEE3", surface: "#F7FAF5", fill: "#CCDDC2", accent: "#4E7A3A"),
                    dark: Palette(background: "#121C0F", surface: "#1E2D18", fill: "#2B4022", accent: "#8FC774"),
                    lightBackdrop: ThemeBackdrop(top: "#E7EEE3", mid: "#F7FAF5", bottom: "#CCDDC2", blobs: [.init(color: "#4E7A3A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F7FAF5", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#4E7A3A"),
                    darkBackdrop: ThemeBackdrop(top: "#121C0F", mid: "#1E2D18", bottom: "#2B4022", blobs: [.init(color: "#8FC774", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1E2D18", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#8FC774")),
        ColorPreset(id: "tiger",
                    name: "虎", titleKey: "theme_preset_tiger",
                    light: Palette(background: "#F6EADC", surface: "#FDF8F0", fill: "#EAD2B4", accent: "#C26A1E"),
                    dark: Palette(background: "#271A0D", surface: "#3C2915", fill: "#533B20", accent: "#E89B3C"),
                    lightBackdrop: ThemeBackdrop(top: "#F6EADC", mid: "#FDF8F0", bottom: "#EAD2B4", blobs: [.init(color: "#C26A1E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FDF8F0", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#C26A1E"),
                    darkBackdrop: ThemeBackdrop(top: "#271A0D", mid: "#3C2915", bottom: "#533B20", blobs: [.init(color: "#E89B3C", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#3C2915", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#E89B3C")),
        ColorPreset(id: "dog",
                    name: "狗", titleKey: "theme_preset_dog",
                    light: Palette(background: "#EFE9E0", surface: "#F9F6F0", fill: "#DBCFBC", accent: "#8B6E4A"),
                    dark: Palette(background: "#1F1A14", surface: "#2F2820", fill: "#41382C", accent: "#C4A97F"),
                    lightBackdrop: ThemeBackdrop(top: "#EFE9E0", mid: "#F9F6F0", bottom: "#DBCFBC", blobs: [.init(color: "#8B6E4A", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F9F6F0", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#8B6E4A"),
                    darkBackdrop: ThemeBackdrop(top: "#1F1A14", mid: "#2F2820", bottom: "#41382C", blobs: [.init(color: "#C4A97F", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#2F2820", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#C4A97F")),
        ColorPreset(id: "sheep",
                    name: "绵羊", titleKey: "theme_preset_sheep",
                    light: Palette(background: "#F2F2F0", surface: "#FBFBF9", fill: "#DEDED8", accent: "#7A7A6E"),
                    dark: Palette(background: "#1A1A18", surface: "#282824", fill: "#383832", accent: "#D8D8CE"),
                    lightBackdrop: ThemeBackdrop(top: "#F2F2F0", mid: "#FBFBF9", bottom: "#DEDED8", blobs: [.init(color: "#7A7A6E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FBFBF9", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#7A7A6E"),
                    darkBackdrop: ThemeBackdrop(top: "#1A1A18", mid: "#282824", bottom: "#383832", blobs: [.init(color: "#D8D8CE", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#282824", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#D8D8CE")),
        ColorPreset(id: "rooster",
                    name: "公鸡", titleKey: "theme_preset_rooster",
                    light: Palette(background: "#F5E9DC", surface: "#FDF8F1", fill: "#EAD3B8", accent: "#C2452E"),
                    dark: Palette(background: "#271812", surface: "#3C261C", fill: "#533626", accent: "#E87850"),
                    lightBackdrop: ThemeBackdrop(top: "#F5E9DC", mid: "#FDF8F1", bottom: "#EAD3B8", blobs: [.init(color: "#C2452E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FDF8F1", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#C2452E"),
                    darkBackdrop: ThemeBackdrop(top: "#271812", mid: "#3C261C", bottom: "#533626", blobs: [.init(color: "#E87850", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#3C261C", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#E87850")),
        ColorPreset(id: "ox",
                    name: "牛", titleKey: "theme_preset_ox",
                    light: Palette(background: "#EAE7E0", surface: "#F8F6F1", fill: "#D4CFC0", accent: "#6E6552"),
                    dark: Palette(background: "#1B1915", surface: "#292620", fill: "#39362C", accent: "#B8AE95"),
                    lightBackdrop: ThemeBackdrop(top: "#EAE7E0", mid: "#F8F6F1", bottom: "#D4CFC0", blobs: [.init(color: "#6E6552", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F8F6F1", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#6E6552"),
                    darkBackdrop: ThemeBackdrop(top: "#1B1915", mid: "#292620", bottom: "#39362C", blobs: [.init(color: "#B8AE95", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#292620", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#B8AE95")),
        ColorPreset(id: "monkey",
                    name: "猴子", titleKey: "theme_preset_monkey",
                    light: Palette(background: "#F0E8DA", surface: "#FBF6EE", fill: "#DED0B8", accent: "#9A7442"),
                    dark: Palette(background: "#221B12", surface: "#352B1D", fill: "#4B3D29", accent: "#CBA267"),
                    lightBackdrop: ThemeBackdrop(top: "#F0E8DA", mid: "#FBF6EE", bottom: "#DED0B8", blobs: [.init(color: "#9A7442", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FBF6EE", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#9A7442"),
                    darkBackdrop: ThemeBackdrop(top: "#221B12", mid: "#352B1D", bottom: "#4B3D29", blobs: [.init(color: "#CBA267", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#352B1D", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#CBA267")),
        ColorPreset(id: "rat",
                    name: "鼠", titleKey: "theme_preset_rat",
                    light: Palette(background: "#EAEAEC", surface: "#F8F8F9", fill: "#D2D2D6", accent: "#6A6A72"),
                    dark: Palette(background: "#161618", surface: "#232326", fill: "#303036", accent: "#AEAEB8"),
                    lightBackdrop: ThemeBackdrop(top: "#EAEAEC", mid: "#F8F8F9", bottom: "#D2D2D6", blobs: [.init(color: "#6A6A72", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F8F8F9", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#6A6A72"),
                    darkBackdrop: ThemeBackdrop(top: "#161618", mid: "#232326", bottom: "#303036", blobs: [.init(color: "#AEAEB8", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#232326", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#AEAEB8")),
        ColorPreset(id: "pig",
                    name: "猪", titleKey: "theme_preset_pig",
                    light: Palette(background: "#F8E8EC", surface: "#FEF6F8", fill: "#EFD0D9", accent: "#D1688B"),
                    dark: Palette(background: "#28171E", surface: "#3E2530", fill: "#573444", accent: "#F2A0BE"),
                    lightBackdrop: ThemeBackdrop(top: "#F8E8EC", mid: "#FEF6F8", bottom: "#EFD0D9", blobs: [.init(color: "#D1688B", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FEF6F8", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#D1688B"),
                    darkBackdrop: ThemeBackdrop(top: "#28171E", mid: "#3E2530", bottom: "#573444", blobs: [.init(color: "#F2A0BE", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#3E2530", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#F2A0BE")),
        ColorPreset(id: "rabbit",
                    name: "兔", titleKey: "theme_preset_rabbit",
                    light: Palette(background: "#F2ECE6", surface: "#FBF8F4", fill: "#E0D4C6", accent: "#9A8068"),
                    dark: Palette(background: "#201B16", surface: "#312A22", fill: "#443A2F", accent: "#CCB79E"),
                    lightBackdrop: ThemeBackdrop(top: "#F2ECE6", mid: "#FBF8F4", bottom: "#E0D4C6", blobs: [.init(color: "#9A8068", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#FBF8F4", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#9A8068"),
                    darkBackdrop: ThemeBackdrop(top: "#201B16", mid: "#312A22", bottom: "#443A2F", blobs: [.init(color: "#CCB79E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#312A22", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#CCB79E")),
        ColorPreset(id: "dragon",
                    name: "龙", titleKey: "theme_preset_dragon",
                    light: Palette(background: "#E6EEE4", surface: "#F6FAF4", fill: "#C8DDC0", accent: "#3E7A32"),
                    dark: Palette(background: "#101C0E", surface: "#1C2E18", fill: "#294223", accent: "#88C86E"),
                    lightBackdrop: ThemeBackdrop(top: "#E6EEE4", mid: "#F6FAF4", bottom: "#C8DDC0", blobs: [.init(color: "#3E7A32", x: 0.72, y: 0.24, width: 0.60, opacity: 0.55), .init(color: "#F6FAF4", x: 0.26, y: 0.76, width: 0.85, opacity: 0.30)], border: "#3E7A32"),
                    darkBackdrop: ThemeBackdrop(top: "#101C0E", mid: "#1C2E18", bottom: "#294223", blobs: [.init(color: "#88C86E", x: 0.72, y: 0.24, width: 0.60, opacity: 0.30), .init(color: "#1C2E18", x: 0.26, y: 0.76, width: 0.85, opacity: 0.22)], border: "#88C86E")),
        ColorPreset(id: "onemonokai",
                    name: "OneMonokai 80s",
                    light: Palette(background: "#EAE9E3", surface: "#F7F6F0", fill: "#D4D2C4", accent: "#A07AB8"),
                    dark: Palette(background: "#0E0E12", surface: "#191920", fill: "#26262F", accent: "#E0A0E8",
                                  text: "#F8F8F2", textSecondary: "#9BA0A6", border: "#3C3C45",
                                  success: "#A6E22E", warning: "#FD971F", danger: "#F92672")),
    ] + generatedCatalog

    static func preset(id: String?) -> ColorPreset? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }
}

extension ColorPreset.Palette {
    func lightPolished() -> Self {
        ColorPreset.Palette(
            background: polishedLightHex(background, tone: .background),
            surface: polishedLightHex(surface, tone: .surface),
            fill: polishedLightHex(fill, tone: .fill),
            accent: polishedLightHex(accent, tone: .accent),
            text: text.map { polishedLightHex($0, tone: .text) },
            textSecondary: textSecondary.map { polishedLightHex($0, tone: .secondaryText) },
            border: border.map { polishedLightHex($0, tone: .border) },
            success: success.map { polishedLightHex($0, tone: .semantic) },
            warning: warning.map { polishedLightHex($0, tone: .semantic) },
            danger: danger.map { polishedLightHex($0, tone: .semantic) }
        )
    }
}

enum AppTheme: Int, CaseIterable {
    case light = 1
    case dark = 2

    var displayName: String {
        switch self {
        case .light: return "light_mode".localized
        case .dark: return "dark_mode".localized
        }
    }
}

enum ThemeColorSlot: String, CaseIterable, Identifiable {
    case accent
    case background
    case surface
    case fill
    case border
    case text

    var id: String { rawValue }

    var defaultHex: String {
        switch self {
        case .accent: return "#007AFF"
        case .background: return "#121216"
        case .surface: return "#1E1E22"
        case .fill: return "#3A3A3E"
        case .border: return "#3D3D42"
        case .text: return "#FFFFFF"
        }
    }

    var titleKey: String {
        switch self {
        case .accent: return "accent_color"
        case .background: return "color_background"
        case .surface: return "color_surface"
        case .fill: return "color_fill"
        case .border: return "color_border"
        case .text: return "color_text"
        }
    }
}

@MainActor
@Observable
class ThemeManager: @unchecked Sendable {
    static let shared = ThemeManager()

    private let themeChangeSubject = PassthroughSubject<Void, Never>()
    var themeDidChange: AnyPublisher<Void, Never> { themeChangeSubject.eraseToAnyPublisher() }

    var selectedTheme: AppTheme = .dark {
        didSet {
            UserDefaults.standard.set(selectedTheme.rawValue, forKey: "Feather.userInterfaceStyle")
            accentForeground = readableAccent()
            themeChangeSubject.send()

            DispatchQueue.main.async { [weak self] in
                self?.updateUserInterfaceStyle()
            }
            Task { @MainActor in AppPrewarmer.scheduleVisualCachePrewarm() }
        }
    }

    var liquidGlassEnabled: Bool = {
        if UserDefaults.standard.object(forKey: "APP.liquidGlass") == nil { return false }
        return UserDefaults.standard.bool(forKey: "APP.liquidGlass")
    }() {
        didSet {
            UserDefaults.standard.set(liquidGlassEnabled, forKey: "APP.liquidGlass")
        }
    }

    var glassIntensity: Double = {
        if let value = UserDefaults.standard.object(forKey: "APP.glassIntensity") as? Double {
            return min(max(value, 0), 1)
        }
        if let stored = UserDefaults.standard.object(forKey: "APP.liquidGlass") as? Bool {
            return stored ? 1 : 0
        }
        return 0
    }() {
        didSet {
            let clamped = min(max(glassIntensity, 0), 1)
            if clamped != glassIntensity { glassIntensity = clamped; return }
            Self.scheduleSave("glassIntensity") {
                UserDefaults.standard.set(clamped, forKey: "APP.glassIntensity")
            }
        }
    }

    private static let themeSaveQueue = DispatchQueue(label: "app.theme.save", qos: .utility)
    private static var themeSaveWorkItems: [String: DispatchWorkItem] = [:]

    private static func scheduleSave(_ key: String, _ write: @escaping () -> Void) {
        themeSaveWorkItems[key]?.cancel()
        let work = DispatchWorkItem(block: write)
        themeSaveWorkItems[key] = work
        themeSaveQueue.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    var glassStyle: GlassStyle? = {
        guard let raw = UserDefaults.standard.string(forKey: "APP.glassStyle") else { return nil }
        return GlassStyle(rawValue: raw)
    }() {
        didSet {
            if let glassStyle {
                UserDefaults.standard.set(glassStyle.rawValue, forKey: "APP.glassStyle")
            } else {
                UserDefaults.standard.removeObject(forKey: "APP.glassStyle")
            }
            Task { @MainActor in AppPrewarmer.scheduleVisualCachePrewarm() }
        }
    }

    var hdrStrength: Double = {
        if UserDefaults.standard.object(forKey: "APP.hdrStrength") == nil { return 0.8 }
        return UserDefaults.standard.double(forKey: "APP.hdrStrength")
    }() {
        didSet {
            let value = hdrStrength
            Self.scheduleSave("hdrStrength") {
                UserDefaults.standard.set(value, forKey: "APP.hdrStrength")
            }
        }
    }

    var hdrColorEnabled: Bool = {
        if UserDefaults.standard.object(forKey: "APP.hdrColorEnabled") == nil { return true }
        return UserDefaults.standard.bool(forKey: "APP.hdrColorEnabled")
    }() {
        didSet {
            UserDefaults.standard.set(hdrColorEnabled, forKey: "APP.hdrColorEnabled")
        }
    }

    var cornerScale: CGFloat = AppCorner.storedScale() {
        didSet {
            let clamped = min(max(cornerScale, AppCorner.minScale), AppCorner.maxScale)
            AppCorner.updateCachedScale(clamped)
            Self.scheduleSave("cornerScale") {
                UserDefaults.standard.set(Double(clamped), forKey: "APP.cornerScaleCustom")
            }
        }
    }

    private var fontApplyTask: Task<Void, Never>?

    private func scheduleFontApply() {
        fontApplyTask?.cancel()
        fontApplyTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled else { return }
            AppFontResolver.applyUIKitFonts()
        }
    }

    var fontFamily: AppFontFamily = {
        guard let raw = UserDefaults.standard.string(forKey: "APP.fontFamily"),
              let family = AppFontFamily(rawValue: raw) else { return .yahei }
        return family
    }() {
        didSet {
            guard oldValue != fontFamily else { return }
            AppFontResolver.activeFamily = fontFamily
            UserDefaults.standard.set(fontFamily.rawValue, forKey: "APP.fontFamily")
            themeChangeSubject.send()
            scheduleFontApply()
        }
    }

    var customFontFamily: String? = {
        guard let name = UserDefaults.standard.string(forKey: "APP.customFontFamily"),
              !name.isEmpty else { return nil }
        return name
    }() {
        didSet {
            guard oldValue != customFontFamily else { return }
            AppFontResolver.activeCustomFamily = customFontFamily
            if let value = customFontFamily, !value.isEmpty {
                UserDefaults.standard.set(value, forKey: "APP.customFontFamily")
            } else {
                UserDefaults.standard.removeObject(forKey: "APP.customFontFamily")
            }
            themeChangeSubject.send()
            scheduleFontApply()
        }
    }

    var accentColor: Color = Color(hex: "#007AFF") {
        didSet {
            accentForeground = readableAccent()
            updateWindowTintColor()
            saveAccentColor()
            themeChangeSubject.send()
            Task { @MainActor in AppPrewarmer.scheduleVisualCachePrewarm() }
        }
    }

    private(set) var accentForeground: Color = Color(hex: "#007AFF")

    var useCustomBackground: Bool = UserDefaults.standard.bool(forKey: "APP.customBackgroundOn") {
        didSet {
            UserDefaults.standard.set(useCustomBackground, forKey: "APP.customBackgroundOn")
        }
    }

    var customBackgroundColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customBackground") ?? "#121216") {
        didSet {
            UserDefaults.standard.set(customBackgroundColor.toHex(), forKey: "APP.customBackground")
        }
    }

    var useCustomSurface: Bool = UserDefaults.standard.bool(forKey: "APP.customSurfaceOn") {
        didSet {
            UserDefaults.standard.set(useCustomSurface, forKey: "APP.customSurfaceOn")
        }
    }

    var customSurfaceColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customSurface") ?? "#1E1E22") {
        didSet {
            UserDefaults.standard.set(customSurfaceColor.toHex(), forKey: "APP.customSurface")
        }
    }

    var useCustomBorder: Bool = UserDefaults.standard.bool(forKey: "APP.customBorderOn") {
        didSet {
            UserDefaults.standard.set(useCustomBorder, forKey: "APP.customBorderOn")
        }
    }

    var customBorderColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customBorder") ?? "#3D3D42") {
        didSet {
            UserDefaults.standard.set(customBorderColor.toHex(), forKey: "APP.customBorder")
        }
    }

    var useCustomText: Bool = UserDefaults.standard.bool(forKey: "APP.customTextOn") {
        didSet {
            UserDefaults.standard.set(useCustomText, forKey: "APP.customTextOn")
        }
    }

    var customTextColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customText") ?? "#FFFFFF") {
        didSet {
            UserDefaults.standard.set(customTextColor.toHex(), forKey: "APP.customText")
        }
    }

    var useCustomFill: Bool = UserDefaults.standard.bool(forKey: "APP.customFillOn") {
        didSet {
            UserDefaults.standard.set(useCustomFill, forKey: "APP.customFillOn")
        }
    }

    var customFillColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customFill") ?? "#3A3A3E") {
        didSet {
            UserDefaults.standard.set(customFillColor.toHex(), forKey: "APP.customFill")
        }
    }

    private static let clearedPresetSentinel = "none"

    var activePresetID: String? = {
        let raw = UserDefaults.standard.string(forKey: "APP.activePreset")
        if raw == ThemeManager.clearedPresetSentinel { return nil }
        return raw ?? "catppuccin-macchiato"
    }() {
        didSet {
            if let activePresetID {
                UserDefaults.standard.set(activePresetID, forKey: "APP.activePreset")
            } else {
                UserDefaults.standard.set(Self.clearedPresetSentinel, forKey: "APP.activePreset")
            }
        }
    }

    var activePreset: ColorPreset? {
        ColorPreset.preset(id: activePresetID)
    }

    var glassMaterial: Material {
        switch glassStyle {
        case .clear: return .ultraThinMaterial
        case .glossy: return .thinMaterial
        case .frosted: return .regularMaterial
        case .water: return .thinMaterial
        case .shiny: return .thinMaterial
        case nil: return .ultraThinMaterial
        }
    }

    var glassBlurStyle: UIBlurEffect.Style {
        switch glassStyle {
        case .clear: return .systemUltraThinMaterial
        case .glossy: return .systemMaterial
        case .frosted: return .systemThickMaterial
        case .water: return .systemThinMaterial
        case .shiny: return .systemMaterial
        case nil: return .systemThinMaterial
        }
    }

    func syncGlassEnabledToIntensity() {
        let enabled = glassIntensity > 0.01
        if enabled, glassStyle == nil { glassStyle = .clear }
        if liquidGlassEnabled != enabled { liquidGlassEnabled = enabled }
    }

    func applyPreset(_ preset: ColorPreset) {
        activePresetID = preset.id
        if preset.glass != nil || preset.isGlassPreset {
            let targetIntensity = Self.glassIntensity(for: preset.glass)
            if glassIntensity != targetIntensity { glassIntensity = targetIntensity }
            if glassStyle != preset.glass { glassStyle = preset.glass }
            let enabled = preset.glass != nil
            if liquidGlassEnabled != enabled { liquidGlassEnabled = enabled }
        }
        applyActivePresetColors()
        Task { @MainActor in AppPrewarmer.scheduleVisualCachePrewarm() }
    }

    private static func glassIntensity(for style: GlassStyle?) -> Double {
        switch style {
        case .clear: return 0.32
        case .glossy, .frosted, .water: return 0.5
        case .shiny: return 1
        case nil: return 0
        }
    }

    func clearPreset() {
        guard activePresetID != nil else { return }
        activePresetID = nil
        if glassStyle != nil {
            glassStyle = nil
            liquidGlassEnabled = true
        }
        useCustomText = false
        useCustomBorder = false
    }

    func applyActivePresetColors() {
        guard let preset = activePreset else { return }
        let palette = preset.palette(isDark: isDarkMode)
        let background = Color(hex: palette.background)
        let darkText = background.isLight

        if customBackgroundColor.toHex() != palette.background { customBackgroundColor = background }
        if customSurfaceColor.toHex() != palette.surface { customSurfaceColor = Color(hex: palette.surface) }
        if customFillColor.toHex() != palette.fill { customFillColor = Color(hex: palette.fill) }
        if !useCustomBackground { useCustomBackground = true }
        if !useCustomSurface { useCustomSurface = true }
        if !useCustomFill { useCustomFill = true }

        let textHex = palette.text ?? (darkText ? "#1C1C1E" : "#F5F5F7")
        let borderHex = palette.border ?? preset.backdrop(isDark: isDarkMode)?.border ?? (darkText ? "#8A8A8E" : "#5A5A5E")
        if customTextColor.toHex() != textHex { customTextColor = Color(hex: textHex) }
        if customBorderColor.toHex() != borderHex { customBorderColor = Color(hex: borderHex) }
        if !useCustomText { useCustomText = true }
        if !useCustomBorder { useCustomBorder = true }

        let accent = Color(hex: palette.accent)
        if accent.toHex() != accentColor.toHex() {
            accentColor = accent
        }
    }

    func color(for slot: ThemeColorSlot) -> Color {
        switch slot {
        case .accent: return accentColor
        case .background: return backgroundPrimary
        case .surface: return surfacePrimary
        case .fill: return fillPrimary
        case .border: return borderPrimary
        case .text: return textPrimary
        }
    }

    func setColor(_ color: Color, for slot: ThemeColorSlot) {
        clearPreset()
        switch slot {
        case .accent:
            accentColor = color
        case .background:
            customBackgroundColor = color
            useCustomBackground = true
        case .surface:
            customSurfaceColor = color
            useCustomSurface = true
        case .fill:
            customFillColor = color
            useCustomFill = true
        case .border:
            customBorderColor = color
            useCustomBorder = true
        case .text:
            customTextColor = color
            useCustomText = true
        }
    }

    func isCustomized(_ slot: ThemeColorSlot) -> Bool {
        switch slot {
        case .accent:
            return accentColor.toHex().uppercased() != slot.defaultHex.uppercased()
        case .background: return useCustomBackground
        case .surface: return useCustomSurface
        case .fill: return useCustomFill
        case .border: return useCustomBorder
        case .text: return useCustomText
        }
    }

    func resetColor(_ slot: ThemeColorSlot) {
        clearPreset()
        let fallback = Color(hex: slot.defaultHex)
        switch slot {
        case .accent:
            accentColor = fallback
        case .background:
            customBackgroundColor = fallback
            useCustomBackground = false
        case .surface:
            customSurfaceColor = fallback
            useCustomSurface = false
        case .fill:
            customFillColor = fallback
            useCustomFill = false
        case .border:
            customBorderColor = fallback
            useCustomBorder = false
        case .text:
            customTextColor = fallback
            useCustomText = false
        }
    }

    func resetAllColors() {
        clearPreset()
        accentColor = Color(hex: ThemeColorSlot.accent.defaultHex)
        customBackgroundColor = Color(hex: ThemeColorSlot.background.defaultHex)
        customSurfaceColor = Color(hex: ThemeColorSlot.surface.defaultHex)
        customFillColor = Color(hex: ThemeColorSlot.fill.defaultHex)
        customBorderColor = Color(hex: ThemeColorSlot.border.defaultHex)
        customTextColor = Color(hex: ThemeColorSlot.text.defaultHex)
        useCustomBackground = false
        useCustomSurface = false
        useCustomFill = false
        useCustomBorder = false
        useCustomText = false
    }

    private static let legacyGlassPresetIDs: Set<String> = [
        "glass-none", "glass-clear", "glass-glossy", "glass-shiny", "glass-frosted", "glass-water"
    ]

    @ObservationIgnored private var notificationObserver: Any?
    @ObservationIgnored private var lastAppliedAccentHex: String?

    private init() {
        let defaults = UserDefaults.standard
        let needsGlassReset = !defaults.bool(forKey: "APP.glassDefaultV2")
        if needsGlassReset {
            defaults.removeObject(forKey: "APP.liquidGlass")
            defaults.removeObject(forKey: "APP.glassIntensity")
            defaults.removeObject(forKey: "APP.glassStyle")
            defaults.set(true, forKey: "APP.glassDefaultV2")
            liquidGlassEnabled = false
            glassIntensity = 0
            glassStyle = nil
        }
        if defaults.string(forKey: "APP.glassStyle") == GlassStyle.frosted.rawValue {
            defaults.set(GlassStyle.clear.rawValue, forKey: "APP.glassStyle")
            glassStyle = .clear
        }
        if defaults.string(forKey: "APP.glassStyle") == GlassStyle.clear.rawValue,
           let stored = defaults.object(forKey: "APP.glassIntensity") as? Double,
           stored == 0.2 {
            defaults.set(0.32, forKey: "APP.glassIntensity")
            glassIntensity = 0.32
        }
        for legacy in [GlassStyle.glossy, .shiny, .water]
        where defaults.string(forKey: "APP.glassStyle") == legacy.rawValue {
            defaults.set(GlassStyle.clear.rawValue, forKey: "APP.glassStyle")
            glassStyle = .clear
        }

        if let theme = Self.storedTheme() {
            selectedTheme = theme
        }

        updateAccentColor()
        accentForeground = readableAccent()

        if let id = activePresetID, Self.legacyGlassPresetIDs.contains(id) {
            activePresetID = "catppuccin-macchiato"
        }

        notificationObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in

            DispatchQueue.main.async {
                self?.updateAccentColor()
            }
        }

        DispatchQueue.main.async { [weak self] in
            self?.updateUserInterfaceStyle()
        }
    }

    deinit {
        if let observer = notificationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func updateAccentColor() {
        let savedColorHex = UserDefaults.standard.string(forKey: "APP.userTintColor") ?? "#007AFF"
        guard savedColorHex != lastAppliedAccentHex else { return }
        let newColor = Color(hex: savedColorHex)

        guard newColor.toHex() != accentColor.toHex() else { return }
        lastAppliedAccentHex = savedColorHex
        accentColor = newColor
    }

    private func saveAccentColor() {
        let hex = accentColor.toHex()
        lastAppliedAccentHex = hex
        UserDefaults.standard.set(hex, forKey: "APP.userTintColor")
    }

    private func readableAccent() -> Color {
        let dark = isDarkMode
        let base = dark ? AppPalette.darkCard : AppPalette.lightCard
        let target: Double = dark ? 5.5 : 4.5
        let baseLuminance = base.relativeLuminance

        func contrast(_ color: Color) -> Double {
            let luminance = color.relativeLuminance
            return (max(luminance, baseLuminance) + 0.05) / (min(luminance, baseLuminance) + 0.05)
        }

        guard contrast(accentColor) < target else { return accentColor }

        let mixer: Color = dark ? .white : .black
        for step in 1...12 {
            let candidate = blended(accentColor, with: mixer, CGFloat(step) / 40)
            if contrast(candidate) >= target { return candidate }
        }
        return blended(accentColor, with: mixer, 0.30)
    }

    private func updateWindowTintColor() {
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            for window in windowScene.windows {
                window.tintColor = UIColor(accentColor)
            }
        }
    }

    static func storedTheme() -> AppTheme? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "Feather.userInterfaceStyle") != nil else { return nil }
        return AppTheme(rawValue: defaults.integer(forKey: "Feather.userInterfaceStyle"))
    }

    var isDarkMode: Bool {
        switch selectedTheme {
        case .light:
            return false
        case .dark:
            return true
        }
    }

    var onAccent: Color {
        accentColor.isLight ? Color(hex: "#0B1220") : Color.white
    }

    var capsuleForeground: Color {
        liquidGlassEnabled ? accentForeground : accentColor
    }

    var buttonPrimaryFill: Color { accentColor }
    var buttonPrimaryText: Color { onAccent }

    var buttonSecondaryFill: Color {
        adaptiveColor(light: Color(.secondarySystemFill), dark: tonal(0.14))
    }
    var buttonSecondaryText: Color { textPrimary }

    private static var lastResolvedStyle: UIUserInterfaceStyle = .dark

    static func currentInterfaceStyle() -> UIUserInterfaceStyle {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windowStyle = scenes
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow })?
            .traitCollection.userInterfaceStyle
            ?? scenes.first?.traitCollection.userInterfaceStyle

        if let windowStyle, windowStyle != .unspecified {
            lastResolvedStyle = windowStyle
            return windowStyle
        }

        let currentStyle = UITraitCollection.current.userInterfaceStyle
        if currentStyle != .unspecified {
            lastResolvedStyle = currentStyle
            return currentStyle
        }

        return lastResolvedStyle
    }

    private var darkBase: Color {
        AppPalette.darkBackground
    }

    func tonal(_ amount: CGFloat) -> Color {
        blended(darkBase, with: .white, amount)
    }

    var backgroundColor: Color {
        if useCustomBackground {
            if let backdrop = activePreset?.backdrop(isDark: isDarkMode) {
                return Color(hex: backdrop.mid)
            }
            return customBackgroundColor
        }
        if liquidGlassEnabled { return .clear }
        switch selectedTheme {
        case .light:
            return .white
        case .dark:
            return darkBase
        }
    }

    var backgroundPrimary: Color {
        if useCustomBackground { return customBackgroundColor }
        return adaptiveColor(light: Color(.systemBackground), dark: darkBase)
    }

    var backgroundSecondary: Color {
        if useCustomBackground { return shaded(customBackgroundColor, 0.045) }
        return adaptiveColor(light: AppPalette.lightBackgroundSecondary, dark: tonal(0.035))
    }

    var backgroundTertiary: Color {
        if useCustomBackground { return shaded(customBackgroundColor, 0.085) }
        return adaptiveColor(light: Color(.tertiarySystemBackground), dark: tonal(0.07))
    }

    var surfacePrimary: Color {
        if useCustomSurface { return customSurfaceColor }
        if useCustomBackground { return shaded(customBackgroundColor, 0.05) }
        return adaptiveColor(light: AppPalette.lightCard, dark: AppPalette.darkCard)
    }

    var defaultSurfaceTint: Color? {
        guard !liquidGlassEnabled, glassStyle == nil, !useCustomSurface, !useCustomBackground else { return nil }
        return isDarkMode
            ? AppPalette.darkCard.opacity(0.62)
            : AppPalette.lightCard.opacity(0.62)
    }

    var presetCardOpacity: Double? {
        activePreset?.backdrop(isDark: isDarkMode)?.cardOpacity
    }

    var presetCardTint: Color? {
        guard let presetCardOpacity else { return nil }
        return surfacePrimary.opacity(presetCardOpacity)
    }

    var surfaceSecondary: Color {
        if useCustomSurface { return shaded(customSurfaceColor, 0.06) }
        if useCustomBackground { return shaded(customBackgroundColor, 0.09) }
        return adaptiveColor(light: AppPalette.lightSurfaceSecondary, dark: tonal(0.12))
    }

    func shaded(_ color: Color, _ delta: CGFloat) -> Color {
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return color }
        let direction: CGFloat = b > 0.5 ? -1 : 1
        let target = min(1, max(0, b + direction * delta))
        return Color(hue: Double(h), saturation: Double(s), brightness: Double(target), opacity: Double(a))
    }

    func blended(_ color: Color, with other: Color, _ ratio: CGFloat) -> Color {
        var r1: CGFloat = 0
        var g1: CGFloat = 0
        var b1: CGFloat = 0
        var a1: CGFloat = 1
        var r2: CGFloat = 0
        var g2: CGFloat = 0
        var b2: CGFloat = 0
        var a2: CGFloat = 1
        guard UIColor(color).getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              UIColor(other).getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return color }
        let t = min(1, max(0, ratio))
        return Color(.sRGB,
                     red: Double(r1 + (r2 - r1) * t),
                     green: Double(g1 + (g2 - g1) * t),
                     blue: Double(b1 + (b2 - b1) * t),
                     opacity: Double(a1 + (a2 - a1) * t))
    }

    var borderPrimary: Color {
        if useCustomBorder { return customBorderColor }
        return adaptiveColor(light: Color(.opaqueSeparator), dark: tonal(0.20))
    }

    func subtleFill(_ opacity: Double) -> Color {
        guard useCustomFill else { return Color.primary.opacity(opacity) }
        return customFillColor.opacity(min(1, opacity * 3))
    }

    func hairline(_ opacity: Double) -> Color {
        useCustomBorder ? borderPrimary : Color.primary.opacity(opacity)
    }

    var borderSecondary: Color {
        if useCustomBorder { return blended(customBorderColor, with: backgroundPrimary, 0.45) }
        return adaptiveColor(light: Color(.separator), dark: tonal(0.28))
    }

    var textPrimary: Color {
        let base: Color
        if useCustomText {
            base = customTextColor
        } else if useCustomBackground {
            base = customBackgroundColor.isLight ? Color(hex: "#1C1C1E") : Color(hex: "#F5F5F7")
        } else {
            base = adaptiveColor(light: Color(.label), dark: ModernDarkColors.textPrimary)
        }
        return base.hdrText
    }

    var textSecondary: Color {
        if let declared = activePreset?.palette(isDark: isDarkMode).textSecondary { return Color(hex: declared) }
        if useCustomText { return blended(customTextColor, with: backgroundPrimary, 0.32) }
        if useCustomBackground { return blended(textPrimary, with: backgroundPrimary, 0.34) }
        return adaptiveColor(light: Color(.secondaryLabel), dark: ModernDarkColors.textSecondary)
    }

    var textTertiary: Color {
        if useCustomText { return blended(customTextColor, with: backgroundPrimary, 0.52) }
        if useCustomBackground { return blended(textPrimary, with: backgroundPrimary, 0.52) }
        return adaptiveColor(light: Color(.tertiaryLabel), dark: ModernDarkColors.textTertiary)
    }

    var fillPrimary: Color {
        if useCustomFill { return customFillColor }
        return adaptiveColor(light: Color(.systemFill), dark: tonal(0.16))
    }

    var fillSecondary: Color {
        if useCustomFill { return blended(customFillColor, with: backgroundPrimary, 0.28) }
        return adaptiveColor(light: Color(.secondarySystemFill), dark: tonal(0.13))
    }

    var fillTertiary: Color {
        if useCustomFill { return blended(customFillColor, with: backgroundPrimary, 0.52) }
        return adaptiveColor(light: Color(.tertiarySystemFill), dark: tonal(0.10))
    }

    var statusSuccess: Color {
        if let declared = activePreset?.palette(isDark: isDarkMode).success { return Color(hex: declared) }
        return adaptiveColor(light: Color(hex: "#34C759"), dark: Color(hex: "#30D158"))
    }

    var statusWarning: Color {
        if let declared = activePreset?.palette(isDark: isDarkMode).warning { return Color(hex: declared) }
        return adaptiveColor(light: Color(hex: "#FF9500"), dark: Color(hex: "#FF9F0A"))
    }

    var statusDanger: Color {
        if let declared = activePreset?.palette(isDark: isDarkMode).danger { return Color(hex: declared) }
        return adaptiveColor(light: Color(hex: "#FF3B30"), dark: Color(hex: "#FF453A"))
    }

    func adaptiveColor(light: Color, dark: Color) -> Color {
        isDarkMode ? dark : light
    }

    func updateUserInterfaceStyle() {
        let target: UIUserInterfaceStyle = selectedTheme == .light ? .light : .dark

        let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in windowScenes {
            for window in scene.windows where window.overrideUserInterfaceStyle != target {
                window.overrideUserInterfaceStyle = target
            }
        }

        UserDefaults.standard.set(selectedTheme.rawValue, forKey: "Feather.userInterfaceStyle")

        DispatchQueue.main.async { [weak self] in
            self?.applyActivePresetColors()
        }
    }

    func syncFromSettings() {
        guard let appTheme = Self.storedTheme() else { return }

        if appTheme != selectedTheme {
            selectedTheme = appTheme
        }
    }
}

enum AppPalette {
    static let lightBackground = Color(hex: "#E4EEF5")
    static let darkBackground = Color(hex: "#06101A")

    static let lightCard = Color.white
    static let darkCard = Color(hex: "#0F1C2B")

    static let lightBackgroundSecondary = Color(hex: "#EEF4F9")
    static let lightSurfaceSecondary = Color(hex: "#F3F7FB")
}

public struct ModernDarkColors {
    static let backgroundPrimary = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let backgroundSecondary = Color(red: 0.11, green: 0.11, blue: 0.13)
    static let backgroundTertiary = Color(red: 0.15, green: 0.15, blue: 0.17)

    static let surfacePrimary = Color(red: 0.12, green: 0.12, blue: 0.14)
    static let surfaceSecondary = Color(red: 0.18, green: 0.18, blue: 0.20)

    static let borderPrimary = Color(red: 0.24, green: 0.24, blue: 0.26)
    static let borderSecondary = Color(red: 0.32, green: 0.32, blue: 0.34)

    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.65, green: 0.65, blue: 0.67)
    static let textTertiary = Color(red: 0.45, green: 0.45, blue: 0.47)

    static let fillPrimary = Color(red: 0.25, green: 0.25, blue: 0.27)
    static let fillSecondary = Color(red: 0.20, green: 0.20, blue: 0.22)
    static let fillTertiary = Color(red: 0.15, green: 0.15, blue: 0.17)
}

enum ThemeMode: String, CaseIterable {
    case light
    case dark

    var displayName: String {
        switch self {
        case .light:
            return "light_mode".localized
        case .dark:
            return "dark_mode".localized
        }
    }
}

struct FloatingThemeSelector: View {
    @Environment(ThemeManager.self) var themeManager
    @Binding var isPresented: Bool

    var body: some View {
        if isPresented {
            ZStack {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isPresented = false
                        }
                    }

                VStack(spacing: 0) {
                    Spacer()

                    VStack(spacing: Spacing.lg) {
                        HStack(spacing: Spacing.xl) {
                            FloatingThemeOption(
                                mode: .light,
                                isSelected: themeManager.selectedTheme == .light,
                                action: {
                                    themeManager.selectedTheme = .light
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        isPresented = false
                                    }
                                }
                            )

                            FloatingThemeOption(
                                mode: .dark,
                                isSelected: themeManager.selectedTheme == .dark,
                                action: {
                                    themeManager.selectedTheme = .dark
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        isPresented = false
                                    }
                                }
                            )
                        }
                        .padding(.horizontal, Spacing.lg)
                    }
                    .padding(.bottom, 80)
                }
            }
            .transition(.opacity)
        }
    }
}

struct FloatingThemeOption: View {
    let mode: ThemeMode
    let isSelected: Bool
    let action: () -> Void

    let isCompactDevice = false

    private var cardSize: CGSize {
        return CGSize(width: 100, height: 120)
    }

    private var fontSize: CGFloat {
        return 12
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppCorner.r(16))
                        .fill(themeBackgroundColor)
                        .frame(width: cardSize.width, height: cardSize.height)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppCorner.r(16))
                                .stroke(isSelected ? ThemeManager.shared.accentColor : Color.clear, lineWidth: 4)
                        )
                        .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 4)

                    VStack(spacing: 8) {
                        HStack {
                            Text("9:41")
                                .font(.app(size: fontSize - 2, weight: .medium))
                                .foregroundColor(themeTextColor)
                            Spacer()
                            HStack(spacing: 3) {
                                Image(systemName: "wifi")
                                    .font(.system(size: fontSize - 2))
                                    .foregroundColor(themeTextColor)
                                Image(systemName: "battery.100")
                                    .font(.system(size: fontSize - 2))
                                    .foregroundColor(themeTextColor)
                            }
                        }
                        .frame(width: cardSize.width * 0.75)
                        .padding(.top, 6)

                        RoundedRectangle(cornerRadius: 12)
                            .fill(themeSearchBarColor)
                            .frame(width: cardSize.width * 0.75, height: fontSize + 6)
                            .overlay(
                                HStack(spacing: 4) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: fontSize - 3))
                                        .foregroundColor(themeSecondaryColor)
                                    Text("search".localized)
                                        .font(.app(size: fontSize - 3))
                                        .foregroundColor(themeSecondaryColor)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                            )

                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.blue)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.green)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.orange)
                                    .frame(width: fontSize + 3, height: fontSize + 3)
                            }
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.purple)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.red)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.teal)
                                    .frame(width: fontSize + 3, height: fontSize + 3)
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                Text(mode.displayName)
                    .font(.app(size: fontSize + 2, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? ThemeManager.shared.accentForeground : .primary)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(ThemeManager.shared.accentForeground)
                        .font(.system(size: fontSize + 6))
                        .scaleEffect(1.2)
                }
            }
            .scaleEffect(isSelected ? 1.05 : 1.0)
            .animation(.spring(response: 0.19, dampingFraction: 0.7), value: isSelected)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var themeBackgroundColor: Color {
        switch mode {
        case .light:
            return Color.white
        case .dark:
            return ModernDarkColors.surfacePrimary
        }
    }

    private var themeTextColor: Color {
        switch mode {
        case .light:
            return Color.black
        case .dark:
            return ModernDarkColors.textPrimary
        }
    }

    private var themeSecondaryColor: Color {
        switch mode {
        case .light:
            return Color.gray
        case .dark:
            return ModernDarkColors.textSecondary
        }
    }

    private var themeSearchBarColor: Color {
        switch mode {
        case .light:
            return Color.gray.opacity(0.1)
        case .dark:
            return ModernDarkColors.surfaceSecondary
        }
    }
}

enum AppCorner {
    static let minScale: CGFloat = 0.5
    static let maxScale: CGFloat = 2.0

    private static var cachedScale: CGFloat?

    static func storedScale() -> CGFloat {
        if let cachedScale { return cachedScale }
        let value = loadScale()
        cachedScale = value
        return value
    }

    static func updateCachedScale(_ scale: CGFloat) {
        cachedScale = min(max(scale, minScale), maxScale)
    }

    private static func loadScale() -> CGFloat {
        let defaults = UserDefaults.standard

        if let stored = defaults.object(forKey: "APP.cornerScaleCustom") as? NSNumber,
           stored.doubleValue > 0 {
            return min(max(CGFloat(stored.doubleValue), minScale), maxScale)
        }

        if let legacy = defaults.object(forKey: "APP.cornerStyle") as? NSNumber {
            let migrated: CGFloat
            switch legacy.intValue {
            case 1: migrated = 0.72
            case 2: migrated = 1.35
            default: migrated = 1.0
            }
            defaults.set(Double(migrated), forKey: "APP.cornerScaleCustom")
            defaults.removeObject(forKey: "APP.cornerStyle")
            return migrated
        }

        return 1.0
    }

    static func r(_ base: CGFloat) -> CGFloat {
        (base * storedScale()).rounded()
    }
}
