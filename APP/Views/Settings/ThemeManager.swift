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

struct ColorPreset: Identifiable {
    struct Palette {
        let background: String
        let surface: String
        let fill: String
        let accent: String
    }

    let id: String
    let name: String
    let light: Palette
    let dark: Palette

    func palette(isDark: Bool) -> Palette {
        isDark ? dark : light
    }

    static let all: [ColorPreset] = [
        ColorPreset(id: "catppuccin-macchiato",
                    name: "Macchiato",
                    light: Palette(background: "#F1F2F6", surface: "#FFFFFF", fill: "#E1E3EA", accent: "#1E66F5"),
                    dark: Palette(background: "#24273A", surface: "#35384D", fill: "#42465C", accent: "#8AADF4")),
        ColorPreset(id: "catppuccin-mocha",
                    name: "Mocha",
                    light: Palette(background: "#EFF1F5", surface: "#FFFFFF", fill: "#CCD0DA", accent: "#1E66F5"),
                    dark: Palette(background: "#1E1E2E", surface: "#313244", fill: "#45475A", accent: "#89B4FA")),
        ColorPreset(id: "nord",
                    name: "Nord",
                    light: Palette(background: "#ECEFF4", surface: "#FFFFFF", fill: "#D8DEE9", accent: "#5E81AC"),
                    dark: Palette(background: "#2E3440", surface: "#3B4252", fill: "#434C5E", accent: "#88C0D0")),
        ColorPreset(id: "dracula",
                    name: "Dracula",
                    light: Palette(background: "#FFFBEB", surface: "#FFFFFF", fill: "#CFCFDE", accent: "#7C3AED"),
                    dark: Palette(background: "#282A36", surface: "#44475A", fill: "#52566E", accent: "#BD93F9")),
        ColorPreset(id: "solarized",
                    name: "Solarized",
                    light: Palette(background: "#FDF6E3", surface: "#FFFBF0", fill: "#EEE8D5", accent: "#268BD2"),
                    dark: Palette(background: "#002B36", surface: "#073642", fill: "#0D4553", accent: "#2AA198")),
        ColorPreset(id: "github",
                    name: "GitHub",
                    light: Palette(background: "#FFFFFF", surface: "#F6F8FA", fill: "#EAEEF2", accent: "#0969DA"),
                    dark: Palette(background: "#0D1117", surface: "#161B22", fill: "#21262D", accent: "#2F81F7")),
        ColorPreset(id: "material",
                    name: "Material Dark",
                    light: Palette(background: "#F4F4F3", surface: "#FFFFFF", fill: "#E7E8E3", accent: "#6750A4"),
                    dark: Palette(background: "#272822", surface: "#3D3E38", fill: "#4E4F4A", accent: "#D0BCFF")),
        ColorPreset(id: "shaded-purple",
                    name: "Shaded Purple",
                    light: Palette(background: "#F4F1F6", surface: "#FFFFFF", fill: "#E6E1EA", accent: "#7B2FBF"),
                    dark: Palette(background: "#6D4F8B", surface: "#7C6197", fill: "#876FA0", accent: "#9F30FF")),
        ColorPreset(id: "amoled",
                    name: "Black Hole",
                    light: Palette(background: "#F4F4F4", surface: "#FFFFFF", fill: "#E6E6E6", accent: "#FF9500"),
                    dark: Palette(background: "#000000", surface: "#1A1A1A", fill: "#2E2E2E", accent: "#FF9F0A"))
    ]

    static func preset(id: String?) -> ColorPreset? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }
}

private final class InterfaceStyleObserverView: UIView {
    var onChange: (() -> Void)?

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        onChange?()
    }
}

enum AppTheme: Int, CaseIterable {
    case light = 1
    case dark = 2
    case system = 0

    var displayName: String {
        switch self {
        case .system: return "follow_system".localized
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

            DispatchQueue.main.async { [weak self] in
                self?.updateUserInterfaceStyle()
            }
        }
    }

    @Published var waterEffectEnabled: Bool = {
        if UserDefaults.standard.object(forKey: "APP.waterEffect") == nil { return true }
        return UserDefaults.standard.bool(forKey: "APP.waterEffect")
    }() {
        didSet {
            UserDefaults.standard.set(waterEffectEnabled, forKey: "APP.waterEffect")
            objectWillChange.send()
        }
    }

    @Published var liquidGlassEnabled: Bool = {
        if UserDefaults.standard.object(forKey: "APP.liquidGlass") == nil { return true }
        return UserDefaults.standard.bool(forKey: "APP.liquidGlass")
    }() {
        didSet {
            UserDefaults.standard.set(liquidGlassEnabled, forKey: "APP.liquidGlass")
            objectWillChange.send()
        }
    }

    @Published var graphicsAcceleration: Bool = {
        if UserDefaults.standard.object(forKey: "APP.graphicsAcceleration") == nil { return true }
        return UserDefaults.standard.bool(forKey: "APP.graphicsAcceleration")
    }() {
        didSet {
            UserDefaults.standard.set(graphicsAcceleration, forKey: "APP.graphicsAcceleration")
        }
    }

    @Published var cornerScale: CGFloat = AppCorner.storedScale() {
        didSet {
            let clamped = min(max(cornerScale, AppCorner.minScale), AppCorner.maxScale)
            UserDefaults.standard.set(Double(clamped), forKey: "APP.cornerScaleCustom")
        }
    }

    @Published var accentColor: Color = Color(hex: "#007AFF") {
        didSet {
            updateWindowTintColor()
            saveAccentColor()
        }
    }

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

    @Published var activePresetID: String? = UserDefaults.standard.string(forKey: "APP.activePreset") {
        didSet {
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

    func applyPreset(_ preset: ColorPreset) {
        activePresetID = preset.id
        applyActivePresetColors()
    }

    func clearPreset() {
        guard activePresetID != nil else { return }
        activePresetID = nil
    }

    func applyActivePresetColors() {
        guard let preset = activePreset else { return }
        let palette = preset.palette(isDark: isDarkMode)
        customBackgroundColor = Color(hex: palette.background)
        customSurfaceColor = Color(hex: palette.surface)
        customFillColor = Color(hex: palette.fill)
        useCustomBackground = true
        useCustomSurface = true
        useCustomFill = true
        let accent = Color(hex: palette.accent)
        if accent.toHex() != accentColor.toHex() {
            accentColor = accent
        }
    }

    func color(for slot: ThemeColorSlot) -> Color {
        switch slot {
        case .accent: return accentColor
        case .background: return customBackgroundColor
        case .surface: return customSurfaceColor
        case .fill: return customFillColor
        case .border: return customBorderColor
        case .text: return customTextColor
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

    private var interfaceStyleObserver: InterfaceStyleObserverView?
    private var notificationObserver: Any?
    private var lastAppliedAccentHex: String?

    private init() {

        let initialTheme: AppTheme
        if let theme = Self.storedTheme() {
            initialTheme = theme
        } else {

            initialTheme = .dark
        }

        _selectedTheme = Published(initialValue: initialTheme)

        updateAccentColor()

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
        case .system:
            return Self.currentInterfaceStyle() == .dark
        }
    }

    static func currentInterfaceStyle() -> UIUserInterfaceStyle {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let style = scenes
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow })?
            .traitCollection.userInterfaceStyle {
            return style
        }
        return UITraitCollection.current.userInterfaceStyle
    }

    private var darkBase: Color {
        .black
    }

    private func tonal(_ amount: CGFloat) -> Color {
        blended(darkBase, with: .white, amount)
    }

    var backgroundColor: Color {
        if useCustomBackground { return customBackgroundColor }
        if liquidGlassEnabled { return .clear }
        switch selectedTheme {
        case .light:
            return .white
        case .dark:
            return darkBase
        case .system:

            if Self.currentInterfaceStyle() == .dark {
                return darkBase
            } else {
                return .white
            }
        }
    }

    var backgroundPrimary: Color {
        if useCustomBackground { return customBackgroundColor }
        return adaptiveColor(light: Color(.systemBackground), dark: darkBase)
    }

    var backgroundSecondary: Color {
        if useCustomBackground { return shaded(customBackgroundColor, 0.045) }
        return adaptiveColor(light: Color(.secondarySystemBackground), dark: tonal(0.035))
    }

    var backgroundTertiary: Color {
        if useCustomBackground { return shaded(customBackgroundColor, 0.085) }
        return adaptiveColor(light: Color(.tertiarySystemBackground), dark: tonal(0.07))
    }

    var surfacePrimary: Color {
        if useCustomSurface { return customSurfaceColor }
        if useCustomBackground { return shaded(customBackgroundColor, 0.05) }
        return adaptiveColor(light: Color(.systemBackground), dark: tonal(0.075))
    }

    var surfaceSecondary: Color {
        if useCustomSurface { return shaded(customSurfaceColor, 0.06) }
        if useCustomBackground { return shaded(customBackgroundColor, 0.09) }
        return adaptiveColor(light: Color(.secondarySystemBackground), dark: tonal(0.12))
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
        return adaptiveColor(light: Color(.label), dark: ModernDarkColors.textPrimary)
    }

    var textSecondary: Color {
        if useCustomText { return blended(customTextColor, with: backgroundPrimary, 0.32) }
        return adaptiveColor(light: Color(.secondaryLabel), dark: ModernDarkColors.textSecondary)
    }

    var textTertiary: Color {
        if useCustomText { return blended(customTextColor, with: backgroundPrimary, 0.52) }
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

        let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in windowScenes {
            for window in scene.windows {
                switch selectedTheme {
                case .light:
                    window.overrideUserInterfaceStyle = .light
                case .dark:
                    window.overrideUserInterfaceStyle = .dark
                case .system:
                    window.overrideUserInterfaceStyle = .unspecified
                }
            }
        }

        UserDefaults.standard.set(selectedTheme.rawValue, forKey: "Feather.userInterfaceStyle")

        installInterfaceStyleObserver()

        DispatchQueue.main.async { [weak self] in
            self?.applyActivePresetColors()
        }
    }

    private func installInterfaceStyleObserver() {
        let view: InterfaceStyleObserverView
        if let existing = interfaceStyleObserver {
            view = existing
        } else {
            let created = InterfaceStyleObserverView(frame: .zero)
            created.isHidden = true
            created.isUserInteractionEnabled = false
            created.onChange = { [weak self] in
                guard let self, self.activePresetID != nil else { return }
                self.applyActivePresetColors()
            }
            interfaceStyleObserver = created
            view = created
        }

        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
              view.superview !== window else { return }
        window.addSubview(view)
    }

    func syncFromSettings() {
        guard let appTheme = Self.storedTheme() else { return }

        if appTheme != selectedTheme {
            selectedTheme = appTheme
        }
    }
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

struct ThemePreviewCard: View {
    let mode: ThemeMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppCorner.r(28))
                        .fill(themeBackgroundColor)
                        .frame(width: 130, height: 220)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppCorner.r(28))
                                .stroke(isSelected ? themeManager.accentColor : borderColor, lineWidth: isSelected ? 3 : 1.5)
                        )
                        .shadow(color: isSelected ? themeManager.accentColor.opacity(0.35) : Color.black.opacity(0.15), radius: isSelected ? 16 : 8, x: 0, y: isSelected ? 8 : 4)

                    VStack(spacing: 0) {
                        statusBar
                        contentArea
                        Spacer(minLength: 0)
                        dockArea
                        homeIndicator
                    }
                    .frame(width: 130, height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(28)))

                    dynamicIsland
                }

                Text(mode.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(themeManager.textPrimary)

                ZStack {
                    Circle()
                        .stroke(isSelected ? themeManager.accentColor : Color.gray.opacity(0.4), lineWidth: 2)
                        .frame(width: 24, height: 24)

                    if isSelected {
                        Circle()
                            .fill(themeManager.accentColor)
                            .frame(width: 24, height: 24)

                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .scaleEffect(isSelected ? 1.03 : 1.0)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isSelected)
    }

    private var statusBar: some View {
        HStack {
            Text("9:41")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(themeTextColor)
            Spacer()
            HStack(spacing: 4) {
                Image(systemName: "cellularbars")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(themeTextColor)
                Image(systemName: "wifi")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(themeTextColor)
                Image(systemName: "battery.100")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(themeTextColor)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var dynamicIsland: some View {
        VStack {
            HStack {
                Spacer()
                Capsule()
                    .fill(themeTextColor.opacity(0.9))
                    .frame(width: 36, height: 7)
                Spacer()
            }
            .padding(.top, 14)
            Spacer()
        }
    }

    private var contentArea: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                widgetView
                VStack(spacing: 6) {
                    iconRow1
                    iconRow2
                }
            }
            .padding(.top, 6)

            HStack(spacing: 8) {
                iconRow3
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var widgetView: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(widgetGradient)
            .frame(width: 50, height: 50)
            .overlay(
                VStack(alignment: .leading, spacing: 3) {
                    Text("widget_weather".localized)
                        .font(.system(size: 7, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                    Spacer()
                    Text("24°")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                    Text("weather_sunny".localized)
                        .font(.system(size: 6))
                        .foregroundColor(.white.opacity(0.8))
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading),
                alignment: .topLeading
            )
    }

    private var iconRow1: some View {
        HStack(spacing: 6) {
            appIcon(color: Color.blue, icon: "envelope.fill")
            appIcon(color: Color.green, icon: "message.fill")
            appIcon(color: Color.orange, icon: "photo.fill")
        }
    }

    private var iconRow2: some View {
        HStack(spacing: 6) {
            appIcon(color: Color.purple, icon: "music.note")
            appIcon(color: Color.red, icon: "heart.fill")
            appIcon(color: Color.teal, icon: "cloud.fill")
        }
    }

    private var iconRow3: some View {
        HStack(spacing: 6) {
            appIcon(color: Color.indigo, icon: "gearshape.fill")
            appIcon(color: Color.pink, icon: "heart.text.square.fill")
            appIcon(color: Color.brown, icon: "book.fill")
            appIcon(color: Color.mint, icon: "cart.fill")
        }
    }

    private var dockArea: some View {
        HStack(spacing: 8) {
            appIcon(color: Color.green, icon: "phone.fill")
            appIcon(color: Color.blue, icon: "safari.fill")
            appIcon(color: Color.green, icon: "message.fill")
            appIcon(color: Color.orange, icon: "music.note")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(16))
                .fill(dockBackgroundColor)
        )
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private var homeIndicator: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(themeTextColor.opacity(0.4))
            .frame(width: 50, height: 4)
            .padding(.bottom, 6)
    }

    private func appIcon(color: Color, icon: String) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(color)
            .frame(width: 16, height: 16)
            .overlay(
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.white)
            )
    }

    private var widgetGradient: LinearGradient {
        LinearGradient(
            colors: mode == .light
                ? [Color(red: 0.4, green: 0.7, blue: 1.0), Color(red: 0.2, green: 0.5, blue: 0.9)]
                : [Color(red: 0.2, green: 0.3, blue: 0.5), Color(red: 0.1, green: 0.2, blue: 0.4)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @EnvironmentObject private var themeManager: ThemeManager

    private var borderColor: Color {
        mode == .light ? Color.gray.opacity(0.25) : Color.gray.opacity(0.35)
    }

    private var themeBackgroundColor: Color {
        switch mode {
        case .light:
            return Color(red: 0.96, green: 0.96, blue: 0.98)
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

    private var dockBackgroundColor: Color {
        switch mode {
        case .light:
            return Color.white.opacity(0.7)
        case .dark:
            return ModernDarkColors.surfaceSecondary.opacity(0.8)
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
                        .shadow(color: isSelected ? ThemeManager.shared.accentColor.opacity(0.4) : Color.black.opacity(0.15), radius: isSelected ? 12 : 6, x: 0, y: 4)

                    VStack(spacing: 8) {

                        HStack {
                            Text("9:41")
                                .font(.system(size: fontSize - 2, weight: .medium))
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
                                        .font(.system(size: fontSize - 3))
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
                    .font(.system(size: fontSize + 2, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? ThemeManager.shared.accentColor : .primary)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(ThemeManager.shared.accentColor)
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

    static func storedScale() -> CGFloat {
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
