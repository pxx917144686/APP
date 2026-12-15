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

enum GlassAppearance: String, CaseIterable, Identifiable {
    case transparent
    case clear
    case glossy
    case shiny
    case frosted

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .transparent: return "glass_appearance_transparent"
        case .clear: return "glass_appearance_clear"
        case .glossy: return "glass_appearance_glossy"
        case .shiny: return "glass_appearance_shiny"
        case .frosted: return "theme_glass_frosted"
        }
    }

    var symbol: String {
        switch self {
        case .transparent: return "square.dashed"
        case .clear: return "circle.dashed"
        case .glossy: return ""
        case .shiny: return "sun.max.fill"
        case .frosted: return "square.filled.on.square"
        }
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
                ? GlassSkin(blur: 34, saturation: 1.15, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.105), fillBottom: .white.opacity(0.058),
                            tintAlpha: 0.16, sheen: 0.14, specular: 0.08, shade: 0.22,
                            rimTop: 0.30, rimMid: 0.05, rimBottom: 0.14, rimWidth: 0.7,
                            shadowOpacity: 0.48, shadowRadius: 24, shadowY: 10, innerGlow: 0)
                : GlassSkin(blur: 44, saturation: 1.05, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.50), fillBottom: .white.opacity(0.34),
                            tintAlpha: 0.12, sheen: 0.06, specular: 0.02, shade: 0.02,
                            rimTop: 0.28, rimMid: 0.04, rimBottom: 0.12, rimWidth: 0.7,
                            shadowOpacity: 0.06, shadowRadius: 24, shadowY: 8, innerGlow: 0)
        case .glossy:
            return dark
                ? GlassSkin(blur: 20, saturation: 1.60, material: .systemMaterial,
                            fillTop: .white.opacity(0.078), fillBottom: .white.opacity(0.034),
                            tintAlpha: 0.10, sheen: 0.22, specular: 0.26, shade: 0.26,
                            rimTop: 0.42, rimMid: 0.06, rimBottom: 0.20, rimWidth: 0.9,
                            shadowOpacity: 0.55, shadowRadius: 26, shadowY: 12, innerGlow: 0)
                : GlassSkin(blur: 36, saturation: 1.10, material: .systemUltraThinMaterial,
                            fillTop: .white.opacity(0.42), fillBottom: .white.opacity(0.26),
                            tintAlpha: 0.10, sheen: 0.08, specular: 0.03, shade: 0.02,
                            rimTop: 0.30, rimMid: 0.05, rimBottom: 0.14, rimWidth: 0.9,
                            shadowOpacity: 0.08, shadowRadius: 24, shadowY: 10, innerGlow: 0)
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
                ? GlassSkin(blur: 18, saturation: 1.40, material: .systemUltraThinMaterial,
                            fillTop: .white.opacity(0.062), fillBottom: Color(hex: "#0E2433").opacity(0.50),
                            tintAlpha: 0.03, sheen: 0.10, specular: 0.07, shade: 0.28,
                            rimTop: 0.44, rimMid: 0.05, rimBottom: 0.22, rimWidth: 0.9,
                            shadowOpacity: 0.55, shadowRadius: 24, shadowY: 10, innerGlow: 0)
                : GlassSkin(blur: 34, saturation: 1.05, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.26), fillBottom: Color(hex: "#D9E6EE").opacity(0.20),
                            tintAlpha: 0.03, sheen: 0.05, specular: 0.02, shade: 0.03,
                            rimTop: 0.34, rimMid: 0.05, rimBottom: 0.18, rimWidth: 0.9,
                            shadowOpacity: 0.08, shadowRadius: 22, shadowY: 8, innerGlow: 0)
        case .shiny:
            return dark
                ? GlassSkin(blur: 14, saturation: 1.65, material: .systemMaterial,
                            fillTop: .white.opacity(0.12), fillBottom: .white.opacity(0.05),
                            tintAlpha: 0.12, sheen: 0.32, specular: 0.36, shade: 0.26,
                            rimTop: 0.55, rimMid: 0.08, rimBottom: 0.26, rimWidth: 1.0,
                            shadowOpacity: 0.60, shadowRadius: 28, shadowY: 12, innerGlow: 0)
                : GlassSkin(blur: 28, saturation: 1.15, material: .systemThickMaterial,
                            fillTop: .white.opacity(0.55), fillBottom: .white.opacity(0.32),
                            tintAlpha: 0.12, sheen: 0.14, specular: 0.06, shade: 0.02,
                            rimTop: 0.42, rimMid: 0.06, rimBottom: 0.18, rimWidth: 1.0,
                            shadowOpacity: 0.10, shadowRadius: 26, shadowY: 11, innerGlow: 0)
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
}

struct ColorPreset: Identifiable {
    struct Palette {
        let background: String
        let surface: String
        let fill: String
        let accent: String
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
        if let number {
            return "theme_preset_numbered".localized(number)
        }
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
        isDark ? dark : light
    }

    func backdrop(isDark: Bool) -> ThemeBackdrop? {
        isDark ? darkBackdrop : lightBackdrop
    }

    static let all: [ColorPreset] = [
        ColorPreset(id: "glass-classic",
                    name: "Classic Glass",
                    titleKey: "theme_glass_classic",
                    subtitleKey: "theme_preset_glass_glossy_sub",
                    glass: .glossy,
                    light: Palette(background: "#DEEAFF", surface: "#F5F9FF", fill: "#BBD4FB", accent: "#0066FF"),
                    dark: Palette(background: "#0B1018", surface: "#17202E", fill: "#243146", accent: "#7FD4FF"),
                    lightBackdrop: ThemeBackdrop(top: "#DEEAFF", mid: "#EAF2FF", bottom: "#BBD4FB",
                                                 blobs: [
                                                     .init(color: "#FFFFFF", x: 0.72, y: 0.22, width: 0.60, opacity: 0.70),
                                                     .init(color: "#0066FF", x: 0.28, y: 0.78, width: 0.85, opacity: 0.25)
                                                 ],
                                                 border: "#A8C4F0"),
                    darkBackdrop: ThemeBackdrop(top: "#0B1018", mid: "#131C2A", bottom: "#243146",
                                                blobs: [
                                                    .init(color: "#7FD4FF", x: 0.72, y: 0.22, width: 0.60, opacity: 0.28),
                                                    .init(color: "#0066FF", x: 0.28, y: 0.78, width: 0.85, opacity: 0.22)
                                                ],
                                                border: "#35507A")),
        ColorPreset(id: "catppuccin-macchiato",
                    name: "Macchiato",
                    titleKey: "theme_preset_macchiato",
                    subtitleKey: "theme_preset_catppuccin_macchiato_sub",
                    number: 1,
                    light: Palette(background: "#C2C3C8", surface: "#E3E4E6", fill: "#C8C9CD", accent: "#989EB8"),
                    dark: Palette(background: "#141520", surface: "#242630", fill: "#191A21", accent: "#D5DCF7"),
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

        ColorPreset(id: "catppuccin-mocha",
                    name: "Mocha",
                    titleKey: "theme_preset_mocha",
                    subtitleKey: "theme_preset_catppuccin_mocha_sub",
                    number: 2,
                    light: Palette(background: "#E8E4F2", surface: "#F7F4FC", fill: "#D2C9E8", accent: "#7B4FD1"),
                    dark: Palette(background: "#181426", surface: "#27213A", fill: "#38304E", accent: "#C6A8FF")),
        ColorPreset(id: "nord",
                    name: "Nord",
                    titleKey: "theme_preset_nord",
                    subtitleKey: "theme_preset_nord_sub",
                    number: 3,
                    light: Palette(background: "#DDE7F0", surface: "#F4F8FC", fill: "#C2D3E4", accent: "#3B6EA8"),
                    dark: Palette(background: "#222C3B", surface: "#334156", fill: "#465873", accent: "#7FC8DE")),
        ColorPreset(id: "dracula",
                    name: "Dracula",
                    titleKey: "theme_preset_dracula",
                    subtitleKey: "theme_preset_dracula_sub",
                    number: 4,
                    light: Palette(background: "#F6E8F7", surface: "#FDF6FD", fill: "#E8C9EA", accent: "#A426A8"),
                    dark: Palette(background: "#241A2B", surface: "#3A2A45", fill: "#4E395C", accent: "#FF79E6")),
        ColorPreset(id: "solarized",
                    name: "Solarized",
                    titleKey: "theme_preset_solarized",
                    subtitleKey: "theme_preset_solarized_sub",
                    number: 5,
                    light: Palette(background: "#F7EBCC", surface: "#FFF8E4", fill: "#EDE0BC", accent: "#B8860B"),
                    dark: Palette(background: "#042C33", surface: "#0B404A", fill: "#145762", accent: "#2AD4C4")),
        ColorPreset(id: "github",
                    name: "GitHub",
                    titleKey: "theme_preset_github",
                    subtitleKey: "theme_preset_github_sub",
                    number: 6,
                    light: Palette(background: "#F0F3F8", surface: "#FFFFFF", fill: "#DDE4EE", accent: "#0B57D0"),
                    dark: Palette(background: "#0B1220", surface: "#172338", fill: "#223451", accent: "#79B8FF")),
        ColorPreset(id: "material",
                    name: "Material Dark",
                    titleKey: "theme_preset_material",
                    subtitleKey: "theme_preset_material_sub",
                    number: 7,
                    light: Palette(background: "#EDE8F7", surface: "#FBF8FE", fill: "#D8CBEF", accent: "#5B3FA8"),
                    dark: Palette(background: "#201B2E", surface: "#332C47", fill: "#47405F", accent: "#D0B4FF")),
        ColorPreset(id: "shaded-purple",
                    name: "Shaded Purple",
                    titleKey: "theme_preset_shaded_purple",
                    subtitleKey: "theme_preset_shaded_purple_sub",
                    number: 8,
                    light: Palette(background: "#E4DEEB", surface: "#F3F0F6", fill: "#EBE1EF", accent: "#765686"),
                    dark: Palette(background: "#574B66", surface: "#6C5674", fill: "#5F4D6B", accent: "#B18EC1"),
                    lightBackdrop: ThemeBackdrop(top: "#E4DEEB", mid: "#E9DDED", bottom: "#E4DAEA",
                                                 blobs: [
                                                     .init(color: "#EAE6F0", x: 0.75, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#D8C7E0", x: 0.25, y: 0.75, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#F0E7F2"),
                    darkBackdrop: ThemeBackdrop(top: "#574B66", mid: "#614A69", bottom: "#564463",
                                                blobs: [
                                                    .init(color: "#70667F", x: 0.75, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#6E507D", x: 0.25, y: 0.75, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#98899E")),

        ColorPreset(id: "amoled",
                    name: "Black Hole",
                    titleKey: "theme_preset_black_hole",
                    subtitleKey: "theme_preset_amoled_sub",
                    number: 9,
                    light: Palette(background: "#F0F0F0", surface: "#FFFFFF", fill: "#DADADA", accent: "#E07B00"),
                    dark: Palette(background: "#000000", surface: "#141414", fill: "#242424", accent: "#FFB020")),
        ColorPreset(id: "chrome",
                    name: "Chrome",
                    titleKey: "theme_preset_chrome",
                    subtitleKey: "theme_preset_chrome_sub",
                    number: 10,
                    light: Palette(background: "#E8F0FE", surface: "#FFFFFF", fill: "#CFE0FA", accent: "#1060C9"),
                    dark: Palette(background: "#131A24", surface: "#1F2A38", fill: "#2D3B4D", accent: "#8CC4FF")),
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
        ColorPreset(id: "forest",
                    name: "Forest",
                    titleKey: "theme_preset_forest",
                    subtitleKey: "theme_preset_forest_sub",
                    number: 13,
                    light: Palette(background: "#DAF0DF", surface: "#F2FBF4", fill: "#B6DEBF", accent: "#1B7A3D"),
                    dark: Palette(background: "#0A2415", surface: "#133A22", fill: "#1D5230", accent: "#5DEB8C")),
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
        ColorPreset(id: "coffee",
                    name: "Coffee",
                    titleKey: "theme_preset_coffee",
                    subtitleKey: "theme_preset_coffee_sub",
                    number: 16,
                    light: Palette(background: "#EFE0CF", surface: "#FBF3E9", fill: "#DCC4A8", accent: "#7A4A22"),
                    dark: Palette(background: "#241811", surface: "#3A271B", fill: "#503626", accent: "#E0A96D")),
        ColorPreset(id: "mint",
                    name: "Mint",
                    titleKey: "theme_preset_mint",
                    subtitleKey: "theme_preset_mint_sub",
                    number: 17,
                    light: Palette(background: "#D3F5EA", surface: "#F1FDF8", fill: "#AEE6D5", accent: "#008573"),
                    dark: Palette(background: "#06241E", surface: "#0D3C32", fill: "#155548", accent: "#5FE8CE")),
        ColorPreset(id: "aurora",
                    name: "Aurora",
                    titleKey: "theme_preset_aurora",
                    subtitleKey: "theme_preset_aurora_sub",
                    number: 18,
                    light: Palette(background: "#D8EDF5", surface: "#F2FBFE", fill: "#B4DBEA", accent: "#0B7C99"),
                    dark: Palette(background: "#06212D", surface: "#0D3949", fill: "#155165", accent: "#5FE0F5")),
        ColorPreset(id: "graphite",
                    name: "Graphite",
                    titleKey: "theme_preset_graphite",
                    subtitleKey: "theme_preset_graphite_sub",
                    number: 19,
                    light: Palette(background: "#E4E6EA", surface: "#F7F8FA", fill: "#CBD0D6", accent: "#3F4752"),
                    dark: Palette(background: "#131417", surface: "#1F2126", fill: "#2C2F36", accent: "#B8C0CC")),
        ColorPreset(id: "neon",
                    name: "Neon",
                    titleKey: "theme_preset_neon",
                    subtitleKey: "theme_preset_neon_sub",
                    number: 20,
                    light: Palette(background: "#F0DAFB", surface: "#FBF3FF", fill: "#DEB9F5", accent: "#A21CAF"),
                    dark: Palette(background: "#1E052B", surface: "#330C47", fill: "#471362", accent: "#FF7BFF")),
        ColorPreset(id: "vaporwave",
                    name: "Vaporwave",
                    titleKey: "theme_preset_vaporwave",
                    subtitleKey: "theme_preset_vaporwave_sub",
                    number: 21,
                    light: Palette(background: "#FBDDF3", surface: "#FFF2FB", fill: "#F2B8E3", accent: "#B5179E"),
                    dark: Palette(background: "#1D0A2E", surface: "#30124A", fill: "#441B66", accent: "#7BE8FF")),
        ColorPreset(id: "retro",
                    name: "Retro",
                    titleKey: "theme_preset_retro",
                    subtitleKey: "theme_preset_retro_sub",
                    number: 22,
                    light: Palette(background: "#FFE8C7", surface: "#FFF7E9", fill: "#F5CE96", accent: "#C26A00"),
                    dark: Palette(background: "#2A0F22", surface: "#431736", fill: "#5C204B", accent: "#FFC857")),
        ColorPreset(id: "matrix",
                    name: "Matrix",
                    titleKey: "theme_preset_matrix",
                    subtitleKey: "theme_preset_matrix_sub",
                    number: 23,
                    light: Palette(background: "#D9F2D9", surface: "#F3FDF3", fill: "#B6E0B6", accent: "#167C36"),
                    dark: Palette(background: "#041C0D", surface: "#0A3318", fill: "#124A23", accent: "#5CF58A")),
        ColorPreset(id: "lava",
                    name: "Lava",
                    titleKey: "theme_preset_lava",
                    subtitleKey: "theme_preset_lava_sub",
                    number: 24,
                    light: Palette(background: "#FFDCD8", surface: "#FFF2F0", fill: "#F5B5AE", accent: "#C92A1A"),
                    dark: Palette(background: "#2A0B08", surface: "#45130E", fill: "#5E1C15", accent: "#FF8A75")),
        ColorPreset(id: "ice",
                    name: "Ice",
                    titleKey: "theme_preset_ice",
                    subtitleKey: "theme_preset_ice_sub",
                    number: 25,
                    light: Palette(background: "#D8EEFF", surface: "#F2FAFF", fill: "#B4D8F5", accent: "#0B74C4"),
                    dark: Palette(background: "#071E33", surface: "#0E3455", fill: "#164A73", accent: "#70CFFF")),
        ColorPreset(id: "lavender",
                    name: "Lavender",
                    titleKey: "theme_preset_lavender",
                    subtitleKey: "theme_preset_lavender_sub",
                    number: 26,
                    light: Palette(background: "#EAE3FA", surface: "#F8F5FE", fill: "#D2C6F0", accent: "#5B3CB5"),
                    dark: Palette(background: "#1B1530", surface: "#2C2249", fill: "#3D3163", accent: "#B9A5FF")),
        ColorPreset(id: "rosegold",
                    name: "Rose Gold",
                    titleKey: "theme_preset_rose_gold",
                    subtitleKey: "theme_preset_rosegold_sub",
                    number: 27,
                    light: Palette(background: "#F9E2DA", surface: "#FFF5F1", fill: "#EFC4B5", accent: "#A85C43"),
                    dark: Palette(background: "#2A1713", surface: "#43251F", fill: "#5C332A", accent: "#F3BA9E")),
        ColorPreset(id: "emerald",
                    name: "Emerald",
                    titleKey: "theme_preset_emerald",
                    subtitleKey: "theme_preset_emerald_sub",
                    number: 28,
                    light: Palette(background: "#D6F2E5", surface: "#F3FCF7", fill: "#ADE2C8", accent: "#0B7A5A"),
                    dark: Palette(background: "#06231B", surface: "#0C3B2D", fill: "#135440", accent: "#5EEBB0")),
        ColorPreset(id: "midnight",
                    name: "Midnight",
                    titleKey: "theme_preset_midnight",
                    subtitleKey: "theme_preset_midnight_sub",
                    number: 29,
                    light: Palette(background: "#DBE3F7", surface: "#F4F7FE", fill: "#BAC9EC", accent: "#1E3FA8"),
                    dark: Palette(background: "#080D1E", surface: "#111B36", fill: "#1C2A4D", accent: "#7CA8FF")),
        ColorPreset(id: "candy",
                    name: "Candy",
                    titleKey: "theme_preset_candy",
                    subtitleKey: "theme_preset_candy_sub",
                    number: 30,
                    light: Palette(background: "#FFDDEC", surface: "#FFF4F9", fill: "#F7BBD6", accent: "#D62E70"),
                    dark: Palette(background: "#2A0A18", surface: "#451226", fill: "#5E1A34", accent: "#FF8FBE")),
        ColorPreset(id: "paper",
                    name: "Paper",
                    titleKey: "theme_preset_paper",
                    subtitleKey: "theme_preset_paper_sub",
                    number: 31,
                    light: Palette(background: "#F2EAD8", surface: "#FDF9EF", fill: "#E2D5B8", accent: "#8A6A2F"),
                    dark: Palette(background: "#1E1B14", surface: "#312C20", fill: "#463F2D", accent: "#E8CE95")),
        ColorPreset(id: "beach-blue",
                    name: "Beach Blue",
                    titleKey: "theme_preset_beach_blue",
                    subtitleKey: "theme_preset_beach_blue_sub",
                    number: 32,
                    light: Palette(background: "#C1C8E9", surface: "#E3E6F5", fill: "#CFD3E4", accent: "#19287C"),
                    dark: Palette(background: "#132062", surface: "#333A5E", fill: "#4F4B54", accent: "#4D5EB7"),
                    lightBackdrop: ThemeBackdrop(top: "#C1C8E9", mid: "#CACEE1", bottom: "#DBD9DE",
                                                 blobs: [
                                                     .init(color: "#C8CDE8", x: 0.25, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#A6AFDB", x: 0.25, y: 0.25, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#DADDEA"),
                    darkBackdrop: ThemeBackdrop(top: "#132062", mid: "#232B51", bottom: "#46414B",
                                                blobs: [
                                                    .init(color: "#15236B", x: 0.25, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#172674", x: 0.25, y: 0.25, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#70758E")),
        ColorPreset(id: "winter-snow",
                    name: "Winter Snow",
                    titleKey: "theme_preset_winter_snow",
                    subtitleKey: "theme_preset_winter_snow_sub",
                    number: 33,
                    light: Palette(background: "#D0D2D1", surface: "#EAEBEA", fill: "#D5D7D6", accent: "#2E3736"),
                    dark: Palette(background: "#2F3433", surface: "#3F4241", fill: "#363C3B", accent: "#646D6D"),
                    lightBackdrop: ThemeBackdrop(top: "#D0D2D1", mid: "#D1D2D1", bottom: "#CDD1D1",
                                                 blobs: [
                                                     .init(color: "#D6D8D8", x: 0.75, y: 0.75, width: 0.55, opacity: 0.60),
                                                     .init(color: "#B1B6B6", x: 0.25, y: 0.75, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#DEE0DF"),
                    darkBackdrop: ThemeBackdrop(top: "#2F3433", mid: "#313433", bottom: "#2B3231",
                                                blobs: [
                                                    .init(color: "#3A403F", x: 0.75, y: 0.75, width: 0.55, opacity: 0.40),
                                                    .init(color: "#2B3332", x: 0.25, y: 0.75, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#797B7A")),
        ColorPreset(id: "thassos-sea",
                    name: "Thassos Sea",
                    titleKey: "theme_preset_thassos_sea",
                    subtitleKey: "theme_preset_thassos_sea_sub",
                    number: 34,
                    light: Palette(background: "#F1F0F2", surface: "#F9F8F9", fill: "#D6DFE6", accent: "#37596C"),
                    dark: Palette(background: "#706E74", surface: "#415361", fill: "#38505D", accent: "#6D92A6"),
                    lightBackdrop: ThemeBackdrop(top: "#F1F0F2", mid: "#D2DBE3", bottom: "#CFDBE2",
                                                 blobs: [
                                                     .init(color: "#EDEDF0", x: 0.75, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#B6C9D3", x: 0.25, y: 0.75, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#DFE6EB"),
                    darkBackdrop: ThemeBackdrop(top: "#706E74", mid: "#334655", bottom: "#2D4654",
                                                blobs: [
                                                    .init(color: "#76767E", x: 0.75, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#335365", x: 0.25, y: 0.75, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#7A8790")),
        ColorPreset(id: "minimalist-forest",
                    name: "Minimalist Forest",
                    titleKey: "theme_preset_minimalist_forest",
                    subtitleKey: "theme_preset_minimalist_forest_sub",
                    number: 35,
                    light: Palette(background: "#CBD7E9", surface: "#E8EDF5", fill: "#CBD5E3", accent: "#345684"),
                    dark: Palette(background: "#263E60", surface: "#2A3F5C", fill: "#191D24", accent: "#6B8FC0"),
                    lightBackdrop: ThemeBackdrop(top: "#CBD7E9", mid: "#C5D1E0", bottom: "#BEC0C4",
                                                 blobs: [
                                                     .init(color: "#D2DDEC", x: 0.75, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#B5C7DF", x: 0.25, y: 0.25, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#D6DEE9"),
                    darkBackdrop: ThemeBackdrop(top: "#263E60", mid: "#1A314F", bottom: "#0D1119",
                                                blobs: [
                                                    .init(color: "#2F4D74", x: 0.75, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#31507B", x: 0.25, y: 0.25, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#6A798D")),
        ColorPreset(id: "green-peaceful",
                    name: "Green Peaceful",
                    titleKey: "theme_preset_green_peaceful",
                    subtitleKey: "theme_preset_green_peaceful_sub",
                    number: 36,
                    light: Palette(background: "#C0D0C5", surface: "#E3EAE5", fill: "#C9DCC9", accent: "#1A491F"),
                    dark: Palette(background: "#11301A", surface: "#264D26", fill: "#1F4323", accent: "#4F8154"),
                    lightBackdrop: ThemeBackdrop(top: "#C0D0C5", mid: "#C3D8C3", bottom: "#C1D5C3",
                                                 blobs: [
                                                     .init(color: "#C9DCCA", x: 0.75, y: 0.75, width: 0.55, opacity: 0.60),
                                                     .init(color: "#A7C0A9", x: 0.25, y: 0.25, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#D5E4D5"),
                    darkBackdrop: ThemeBackdrop(top: "#11301A", mid: "#163F15", bottom: "#133917",
                                                blobs: [
                                                    .init(color: "#19491B", x: 0.75, y: 0.75, width: 0.55, opacity: 0.40),
                                                    .init(color: "#18441D", x: 0.25, y: 0.25, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#688267")),
        ColorPreset(id: "relaxing-night",
                    name: "Relaxing Night",
                    titleKey: "theme_preset_relaxing_night",
                    subtitleKey: "theme_preset_relaxing_night_sub",
                    number: 37,
                    light: Palette(background: "#CDE4F4", surface: "#E9F3FA", fill: "#BFCDE9", accent: "#164B87"),
                    dark: Palette(background: "#2B5676", surface: "#133068", fill: "#0D1B49", accent: "#4A83C3"),
                    lightBackdrop: ThemeBackdrop(top: "#CDE4F4", mid: "#B8C8E7", bottom: "#B8BFD8",
                                                 blobs: [
                                                     .init(color: "#D2E8FA", x: 0.75, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#A5C1E1", x: 0.25, y: 0.25, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#CED8EE"),
                    darkBackdrop: ThemeBackdrop(top: "#2B5676", mid: "#02205C", bottom: "#010F40",
                                                blobs: [
                                                    .init(color: "#316B97", x: 0.75, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#14467E", x: 0.25, y: 0.25, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#5A6E95")),
        ColorPreset(id: "color-fusion",
                    name: "Color Fusion",
                    titleKey: "theme_preset_color_fusion",
                    subtitleKey: "theme_preset_color_fusion_sub",
                    number: 38,
                    light: Palette(background: "#F9E8E0", surface: "#FCF5F1", fill: "#F2E8E4", accent: "#A6565B"),
                    dark: Palette(background: "#805F4F", surface: "#79665E", fill: "#52504C", accent: "#E48F94"),
                    lightBackdrop: ThemeBackdrop(top: "#F9E8E0", mid: "#F0E6E1", bottom: "#DDDBD9",
                                                 blobs: [
                                                     .init(color: "#F8F8E9", x: 0.75, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#F1C7C9", x: 0.25, y: 0.25, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#F5EDEA"),
                    darkBackdrop: ThemeBackdrop(top: "#805F4F", mid: "#6F5A52", bottom: "#494643",
                                                blobs: [
                                                    .init(color: "#94936C", x: 0.75, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#9B5055", x: 0.25, y: 0.25, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#A1948F")),
        ColorPreset(id: "forest-environment",
                    name: "Forest Environment",
                    titleKey: "theme_preset_forest_environment",
                    subtitleKey: "theme_preset_forest_environment_sub",
                    number: 39,
                    light: Palette(background: "#C0D3D9", surface: "#E3EBEE", fill: "#D7D9DB", accent: "#25505F"),
                    dark: Palette(background: "#103543", surface: "#42474C", fill: "#162836", accent: "#5A8899"),
                    lightBackdrop: ThemeBackdrop(top: "#C0D3D9", mid: "#D2D4D7", bottom: "#BCC6CE",
                                                 blobs: [
                                                     .init(color: "#CCDADF", x: 0.25, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#ADC3CC", x: 0.25, y: 0.25, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#E0E1E3"),
                    darkBackdrop: ThemeBackdrop(top: "#103543", mid: "#34393E", bottom: "#091D2B",
                                                blobs: [
                                                    .init(color: "#204553", x: 0.25, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#224A59", x: 0.25, y: 0.25, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#7B7E82")),
        ColorPreset(id: "lavender-blossom",
                    name: "Lavender Blossom",
                    titleKey: "theme_preset_lavender_blossom",
                    subtitleKey: "theme_preset_lavender_blossom_sub",
                    number: 40,
                    light: Palette(background: "#E3DFE7", surface: "#F2F1F4", fill: "#DCD8E6", accent: "#4D406A"),
                    dark: Palette(background: "#554E5E", surface: "#4E4461", fill: "#453D59", accent: "#8577A5"),
                    lightBackdrop: ThemeBackdrop(top: "#E3DFE7", mid: "#D9D3E3", bottom: "#D6D1E0",
                                                 blobs: [
                                                     .init(color: "#E3DEEA", x: 0.75, y: 0.25, width: 0.55, opacity: 0.60),
                                                     .init(color: "#C2BBD2", x: 0.25, y: 0.75, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#E4E0EB"),
                    darkBackdrop: ThemeBackdrop(top: "#554E5E", mid: "#413655", bottom: "#3B3350",
                                                blobs: [
                                                    .init(color: "#5C516E", x: 0.75, y: 0.25, width: 0.55, opacity: 0.40),
                                                    .init(color: "#483C63", x: 0.25, y: 0.75, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#837D91")),
        ColorPreset(id: "onemonokai-80s",
                    name: "OneMonokai 80s",
                    titleKey: "theme_preset_onemonokai_80s",
                    subtitleKey: "theme_preset_onemonokai_80s_sub",
                    number: 41,
                    light: Palette(background: "#BBBCC0", surface: "#E0E1E3", fill: "#C9CAD0", accent: "#A4A4BF"),
                    dark: Palette(background: "#070810", surface: "#262934", fill: "#13141C", accent: "#E2E2FF"),
                    lightBackdrop: ThemeBackdrop(top: "#BBBCC0", mid: "#C3C4CA", bottom: "#BBBCC0",
                                                 blobs: [
                                                     .init(color: "#F6F6FF", x: 0.75, y: 0.20, width: 0.55, opacity: 0.60),
                                                     .init(color: "#C9CDDF", x: 0.25, y: 0.75, width: 0.90, opacity: 0.30)
                                                 ],
                                                 border: "#D5D6DA"),
                    darkBackdrop: ThemeBackdrop(top: "#070810", mid: "#161925", bottom: "#070810",
                                                blobs: [
                                                    .init(color: "#8E8EA6", x: 0.75, y: 0.20, width: 0.55, opacity: 0.40),
                                                    .init(color: "#555C7A", x: 0.25, y: 0.75, width: 0.90, opacity: 0.35)
                                                ],
                                                border: "#686971")),

    ]

    static func preset(id: String?) -> ColorPreset? {
        guard let id else { return nil }
        return all.first { $0.id == id }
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
class ThemeManager: ObservableObject, @unchecked Sendable {
    static let shared = ThemeManager()

    @Published var selectedTheme: AppTheme = .dark {
        didSet {
            UserDefaults.standard.set(selectedTheme.rawValue, forKey: "Feather.userInterfaceStyle")
            accentForeground = readableAccent()

            DispatchQueue.main.async { [weak self] in
                self?.updateUserInterfaceStyle()
            }
        }
    }

    @Published var liquidGlassEnabled: Bool = {
        if UserDefaults.standard.object(forKey: "APP.liquidGlass") == nil { return false }
        return UserDefaults.standard.bool(forKey: "APP.liquidGlass")
    }() {
        didSet {
            UserDefaults.standard.set(liquidGlassEnabled, forKey: "APP.liquidGlass")
        }
    }

    @Published var glassIntensity: Double = {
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
            UserDefaults.standard.set(clamped, forKey: "APP.glassIntensity")
            let enabled = clamped > 0.01
            if liquidGlassEnabled != enabled { liquidGlassEnabled = enabled }
            let style = Self.style(for: clamped)
            if glassStyle != style { glassStyle = style }
        }
    }

    @Published var glassStyle: GlassStyle? = {
        guard let raw = UserDefaults.standard.string(forKey: "APP.glassStyle") else { return nil }
        return GlassStyle(rawValue: raw)
    }() {
        didSet {
            if let glassStyle {
                UserDefaults.standard.set(glassStyle.rawValue, forKey: "APP.glassStyle")
            } else {
                UserDefaults.standard.removeObject(forKey: "APP.glassStyle")
            }
        }
    }

    @Published var hdrStrength: Double = {
        if UserDefaults.standard.object(forKey: "APP.hdrStrength") == nil { return 0.8 }
        return UserDefaults.standard.double(forKey: "APP.hdrStrength")
    }() {
        didSet {
            UserDefaults.standard.set(hdrStrength, forKey: "APP.hdrStrength")
        }
    }

    @Published var hdrColorEnabled: Bool = {
        if UserDefaults.standard.object(forKey: "APP.hdrColorEnabled") == nil { return true }
        return UserDefaults.standard.bool(forKey: "APP.hdrColorEnabled")
    }() {
        didSet {
            UserDefaults.standard.set(hdrColorEnabled, forKey: "APP.hdrColorEnabled")
        }
    }

    @Published var cornerScale: CGFloat = AppCorner.storedScale() {
        didSet {
            let clamped = min(max(cornerScale, AppCorner.minScale), AppCorner.maxScale)
            UserDefaults.standard.set(Double(clamped), forKey: "APP.cornerScaleCustom")
            AppCorner.updateCachedScale(clamped)
        }
    }

    @Published var fontFamily: AppFontFamily = {
        guard let raw = UserDefaults.standard.string(forKey: "APP.fontFamily"),
              let family = AppFontFamily(rawValue: raw) else { return .yahei }
        return family
    }() {
        didSet {
            guard oldValue != fontFamily else { return }
            AppFontResolver.activeFamily = fontFamily
            UserDefaults.standard.set(fontFamily.rawValue, forKey: "APP.fontFamily")
            DispatchQueue.main.async {
                AppFontResolver.applyUIKitFonts()
            }
        }
    }

    @Published var customFontFamily: String? = {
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
            DispatchQueue.main.async {
                AppFontResolver.applyUIKitFonts()
            }
        }
    }

    @Published var accentColor: Color = Color(hex: "#007AFF") {
        didSet {
            accentForeground = readableAccent()
            updateWindowTintColor()
            saveAccentColor()
        }
    }

    private(set) var accentForeground: Color = Color(hex: "#007AFF")

    @Published var useCustomBackground: Bool = UserDefaults.standard.bool(forKey: "APP.customBackgroundOn") {
        didSet {
            UserDefaults.standard.set(useCustomBackground, forKey: "APP.customBackgroundOn")
        }
    }

    @Published var customBackgroundColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customBackground") ?? "#121216") {
        didSet {
            UserDefaults.standard.set(customBackgroundColor.toHex(), forKey: "APP.customBackground")
        }
    }

    @Published var useCustomSurface: Bool = UserDefaults.standard.bool(forKey: "APP.customSurfaceOn") {
        didSet {
            UserDefaults.standard.set(useCustomSurface, forKey: "APP.customSurfaceOn")
        }
    }

    @Published var customSurfaceColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customSurface") ?? "#1E1E22") {
        didSet {
            UserDefaults.standard.set(customSurfaceColor.toHex(), forKey: "APP.customSurface")
        }
    }

    @Published var useCustomBorder: Bool = UserDefaults.standard.bool(forKey: "APP.customBorderOn") {
        didSet {
            UserDefaults.standard.set(useCustomBorder, forKey: "APP.customBorderOn")
        }
    }

    @Published var customBorderColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customBorder") ?? "#3D3D42") {
        didSet {
            UserDefaults.standard.set(customBorderColor.toHex(), forKey: "APP.customBorder")
        }
    }

    @Published var useCustomText: Bool = UserDefaults.standard.bool(forKey: "APP.customTextOn") {
        didSet {
            UserDefaults.standard.set(useCustomText, forKey: "APP.customTextOn")
        }
    }

    @Published var customTextColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customText") ?? "#FFFFFF") {
        didSet {
            UserDefaults.standard.set(customTextColor.toHex(), forKey: "APP.customText")
        }
    }

    @Published var useCustomFill: Bool = UserDefaults.standard.bool(forKey: "APP.customFillOn") {
        didSet {
            UserDefaults.standard.set(useCustomFill, forKey: "APP.customFillOn")
        }
    }

    @Published var customFillColor: Color = Color(hex: UserDefaults.standard.string(forKey: "APP.customFill") ?? "#3A3A3E") {
        didSet {
            UserDefaults.standard.set(customFillColor.toHex(), forKey: "APP.customFill")
        }
    }

    @Published var activePresetID: String? = UserDefaults.standard.string(forKey: "APP.activePreset") {       didSet {
            if let activePresetID {
                UserDefaults.standard.set(activePresetID, forKey: "APP.activePreset")
            } else {
                UserDefaults.standard.removeObject(forKey: "APP.activePreset")
            }
        }
    }

    var activePreset: ColorPreset? {
        ColorPreset.preset(id: activePresetID)
    }

    static func style(for intensity: Double) -> GlassStyle? {
        if intensity <= 0.01 { return nil }
        if intensity < 0.34 { return .clear }
        if intensity < 0.67 { return .glossy }
        return .shiny
    }

    var glassAppearance: GlassAppearance {
        if !liquidGlassEnabled || glassIntensity <= 0.01 { return .transparent }
        switch glassStyle {
        case .clear: return .clear
        case .glossy, .water: return .glossy
        case .shiny: return .shiny
        case .frosted: return .frosted
        case nil: break
        }
        if glassIntensity < 0.34 { return .clear }
        if glassIntensity < 0.67 { return .glossy }
        return .shiny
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

    func applyGlassAppearance(_ appearance: GlassAppearance) {
        let targetStyle: GlassStyle?
        let targetIntensity: Double
        switch appearance {
        case .transparent:
            targetStyle = nil
            targetIntensity = 0
        case .clear:
            targetStyle = .clear
            targetIntensity = 0.2
        case .glossy:
            targetStyle = .glossy
            targetIntensity = 0.5
        case .frosted:
            targetStyle = .frosted
            targetIntensity = 0.5
        case .shiny:
            targetStyle = .shiny
            targetIntensity = 1
        }
        if glassIntensity != targetIntensity { glassIntensity = targetIntensity }
        if glassStyle != targetStyle { glassStyle = targetStyle }
        let enabled = targetStyle != nil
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
    }

    private static func glassIntensity(for style: GlassStyle?) -> Double {
        switch style {
        case .clear: return 0.2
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

        let textHex = darkText ? "#1C1C1E" : "#F5F5F7"
        let borderHex = preset.backdrop(isDark: isDarkMode)?.border ?? (darkText ? "#8A8A8E" : "#5A5A5E")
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

    private var notificationObserver: Any?
    private var lastAppliedAccentHex: String?

    private init() {
        let defaults = UserDefaults.standard
        let needsGlassReset = !defaults.bool(forKey: "APP.glassDefaultV2")
        if needsGlassReset {
            defaults.removeObject(forKey: "APP.liquidGlass")
            defaults.removeObject(forKey: "APP.glassIntensity")
            defaults.removeObject(forKey: "APP.glassStyle")
            defaults.set(true, forKey: "APP.glassDefaultV2")
        }
        if defaults.string(forKey: "APP.glassStyle") == GlassStyle.frosted.rawValue {
            defaults.set(GlassStyle.clear.rawValue, forKey: "APP.glassStyle")
        }
        let glassExplicitlyEnabled = defaults.bool(forKey: "APP.liquidGlass")

        let initialTheme: AppTheme
        if let theme = Self.storedTheme() {
            initialTheme = theme
        } else {
            initialTheme = .dark
        }

        _selectedTheme = Published(initialValue: initialTheme)

        updateAccentColor()
        accentForeground = readableAccent()

        if glassExplicitlyEnabled, let preset = activePreset, preset.glass != nil || preset.isGlassPreset {
            let targetIntensity = Self.glassIntensity(for: preset.glass)
            if glassIntensity != targetIntensity { glassIntensity = targetIntensity }
            if glassStyle != preset.glass { glassStyle = preset.glass }
        } else if glassStyle == nil, glassIntensity > 0.01 {
            let syncedStyle = Self.style(for: glassIntensity)
            if glassStyle != syncedStyle { glassStyle = syncedStyle }
        }
        if let id = activePresetID, Self.legacyGlassPresetIDs.contains(id) {
            activePresetID = "glass-classic"
        }
        if glassExplicitlyEnabled {
            let syncedEnabled = glassIntensity > 0.01
            if liquidGlassEnabled != syncedEnabled { liquidGlassEnabled = syncedEnabled }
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

    private func tonal(_ amount: CGFloat) -> Color {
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
        guard glassStyle == nil, !useCustomSurface, !useCustomBackground else { return nil }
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
        if useCustomText { return customTextColor }
        if useCustomBackground {
            return customBackgroundColor.isLight ? Color(hex: "#1C1C1E") : Color(hex: "#F5F5F7")
        }
        return adaptiveColor(light: Color(.label), dark: ModernDarkColors.textPrimary)
    }

    var textSecondary: Color {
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

    private func adaptiveColor(light: Color, dark: Color) -> Color {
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
    @EnvironmentObject var themeManager: ThemeManager
    @Binding var isPresented: Bool

    var body: some View {
        if isPresented {
            ZStack {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.3)) {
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
                                    withAnimation(.easeInOut(duration: 0.3)) {
                                        isPresented = false
                                    }
                                }
                            )

                            FloatingThemeOption(
                                mode: .dark,
                                isSelected: themeManager.selectedTheme == .dark,
                                action: {
                                    themeManager.selectedTheme = .dark
                                    withAnimation(.easeInOut(duration: 0.3)) {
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
                        .shadow(color: isSelected ? ThemeManager.shared.accentColor.hdrGlow.opacity(0.4) : Color.black.opacity(0.15), radius: isSelected ? 12 : 6, x: 0, y: 4)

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

                        RoundedRectangle(cornerRadius: 10)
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
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.blue)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.green)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.orange)
                                    .frame(width: fontSize + 3, height: fontSize + 3)
                            }
                            HStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.purple)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.red)
                                    .frame(width: fontSize + 3, height: fontSize + 3)

                                RoundedRectangle(cornerRadius: 6)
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
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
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
