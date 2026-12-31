import SwiftUI
import UIKit
import CoreText

enum AppFontFamily: String, CaseIterable, Identifiable {
    case kaiti
    case youyuan
    case songti
    case heiti
    case yahei

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .kaiti: return "font_kaiti"
        case .youyuan: return "font_youyuan"
        case .songti: return "font_songti"
        case .heiti: return "font_heiti"
        case .yahei: return "font_yahei"
        }
    }

    var candidates: [String] {
        switch self {
        case .kaiti:
            return ["Kaiti SC", "STKaiti", "KaiTi", "Kaiti", "Ma Shan Zheng", "PingFang SC"]
        case .youyuan:
            return ["Yuanti SC", "STYuanti", "YouYuan", "YouYuan SC", "ZCOOL KuaiLe", "PingFang SC"]
        case .songti:
            return ["Songti SC", "STSongti", "SimSun", "ZCOOL XiaoWei", "ZCOOLXiaoWei-Regular", "站酷小薇体", "PingFang SC"]
        case .heiti:
            return ["Heiti SC", "STHeitiSC-Medium", "STHeitiSC-Light", "Hiragino Sans GB", "Heiti TC", "PingFang SC"]
        case .yahei:
            return ["Microsoft YaHei", "MicrosoftYaHei", "MSYH", "PingFang SC"]
        }
    }

    var nativeCandidates: [String] {
        switch self {
        case .kaiti:
            return ["Kaiti SC", "STKaiti", "KaiTi", "Kaiti", "Ma Shan Zheng"]
        case .youyuan:
            return ["Yuanti SC", "STYuanti", "YouYuan", "YouYuan SC", "ZCOOL KuaiLe"]
        case .songti:
            return ["Songti SC", "STSongti", "SimSun", "ZCOOL XiaoWei", "ZCOOLXiaoWei-Regular", "站酷小薇体"]
        case .heiti:
            return ["Heiti SC", "STHeitiSC-Medium", "STHeitiSC-Light", "Hiragino Sans GB", "Heiti TC"]
        case .yahei:
            return ["Microsoft YaHei", "MicrosoftYaHei", "MSYH"]
        }
    }

    var displayName: String { titleKey.localized }

    @MainActor
    var hasNativeFont: Bool {
        AppFontResolver.hasNativeFont(self)
    }

    var icon: String {
        switch self {
        case .kaiti: return "pencil.and.outline"
        case .youyuan: return "circle.dashed"
        case .songti: return "character.book.closed"
        case .heiti: return "textformat"
        case .yahei: return "textformat.size"
        }
    }
}

@MainActor
enum AppFontResolver {
    static var activeFamily: AppFontFamily = {
        guard let raw = UserDefaults.standard.string(forKey: "APP.fontFamily"),
              let family = AppFontFamily(rawValue: raw) else { return .yahei }
        return family
    }()

    static var activeCustomFamily: String? = {
        guard let name = UserDefaults.standard.string(forKey: "APP.customFontFamily"),
              !name.isEmpty else { return nil }
        return name
    }() {
        didSet {
            guard oldValue != activeCustomFamily else { return }
            clearCaches()
        }
    }

    private static var nameCache: [String: String] = [:]
    private static var familyCache: [AppFontFamily: String?] = [:]
    private static var nativeCache: [AppFontFamily: Bool] = [:]
    private static var fontCache: [FontKey: Font] = [:]
    private static var registeredBundledFonts = false
    private static let allFamilyNames: Set<String> = Set(UIFont.familyNames)

    private struct FontKey: Hashable {
        let family: AppFontFamily
        let size: CGFloat
        let weight: Font.Weight
        let design: Font.Design
        let scaledSize: CGFloat
    }

    private static func clearCaches() {
        nameCache.removeAll()
        familyCache.removeAll()
        nativeCache.removeAll()
        fontCache.removeAll()
    }

    static func registerBundledFonts() {
        guard !registeredBundledFonts else { return }
        registeredBundledFonts = true
        let urls = ["ttf", "ttc", "otf"].flatMap { ext in
            Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? []
        }
        guard !urls.isEmpty else { return }
        let cfURLs = urls.map { $0 as CFURL } as CFArray
        CTFontManagerRegisterFontURLs(cfURLs, .process, true, nil)
    }

    static func hasNativeFont(_ family: AppFontFamily) -> Bool {
        if let custom = activeCustomFamily {
            return allFamilyNames.contains(custom) || UIFont(name: custom, size: 12) != nil
        }
        if let cached = nativeCache[family] { return cached }
        let available = family.nativeCandidates.contains { candidate in
            allFamilyNames.contains(candidate) || UIFont(name: candidate, size: 12) != nil
        }
        nativeCache[family] = available
        return available
    }

    @MainActor
    static func prewarm(family: AppFontFamily) {
        guard family.hasNativeFont else { return }
        let sample = "设置账户外观ABC0123456789"
        let sizes: [CGFloat] = [13, 15, 17, 22, 34]
        let weights: [UIFont.Weight] = [.regular, .semibold]
        for size in sizes {
            for weight in weights {
                let font = uiFont(for: family, size: size, weight: weight)
                _ = (sample as NSString).size(withAttributes: [.font: font])
            }
        }
    }

    @MainActor
    static func applyUIKitFonts() {
        let family = activeFamily
        let titleFont = uiFont(for: family, size: 17, weight: .semibold)
        let largeFont = uiFont(for: family, size: 34, weight: .bold)
        let tabFont = uiFont(for: family, size: 10, weight: .medium)
        let barFont = uiFont(for: family, size: 17, weight: .regular)

        UINavigationBar.appearance().titleTextAttributes = [.font: titleFont]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: largeFont]
        UITabBarItem.appearance().setTitleTextAttributes([.font: tabFont], for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes([.font: tabFont], for: .selected)
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: barFont], for: .normal)
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: barFont], for: .highlighted)
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: barFont], for: .disabled)

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap({ $0.windows }) {
            refreshBars(in: window, titleFont: titleFont, largeFont: largeFont,
                        tabFont: tabFont, barFont: barFont)
        }
        prewarm(family: family)
    }

    private static func refreshBars(in view: UIView, titleFont: UIFont, largeFont: UIFont,
                                    tabFont: UIFont, barFont: UIFont) {
        if let bar = view as? UINavigationBar {
            func styled(_ appearance: UINavigationBarAppearance) -> UINavigationBarAppearance {
                var titleAttributes = appearance.titleTextAttributes
                titleAttributes[.font] = titleFont
                appearance.titleTextAttributes = titleAttributes
                var largeAttributes = appearance.largeTitleTextAttributes
                largeAttributes[.font] = largeFont
                appearance.largeTitleTextAttributes = largeAttributes
                return appearance
            }
            bar.standardAppearance = styled(bar.standardAppearance)
            if let scrollEdge = bar.scrollEdgeAppearance {
                bar.scrollEdgeAppearance = styled(scrollEdge)
            }
            if let compact = bar.compactAppearance {
                bar.compactAppearance = styled(compact)
            }
            for item in bar.items ?? [] {
                for button in [item.leftBarButtonItem, item.rightBarButtonItem, item.backBarButtonItem] {
                    button?.setTitleTextAttributes([.font: barFont], for: .normal)
                    button?.setTitleTextAttributes([.font: barFont], for: .highlighted)
                    button?.setTitleTextAttributes([.font: barFont], for: .disabled)
                }
            }
        }
        if let tabBar = view as? UITabBar {
            for item in tabBar.items ?? [] {
                item.setTitleTextAttributes([.font: tabFont], for: .normal)
                item.setTitleTextAttributes([.font: tabFont], for: .selected)
            }
        }
        for subview in view.subviews {
            refreshBars(in: subview, titleFont: titleFont, largeFont: largeFont,
                        tabFont: tabFont, barFont: barFont)
        }
    }

    static func familyName(for family: AppFontFamily) -> String? {
        if let custom = activeCustomFamily { return custom }
        return presetFamilyName(for: family)
    }

    static func presetFamilyName(for family: AppFontFamily) -> String? {
        if let cached = familyCache[family] { return cached }
        var resolved: String?
        for candidate in family.candidates {
            if allFamilyNames.contains(candidate) {
                resolved = candidate
                break
            }
            if let font = UIFont(name: candidate, size: 12) {
                resolved = font.familyName
                break
            }
        }
        familyCache[family] = resolved
        return resolved
    }

    static func postScriptName(family: String, weight: Font.Weight) -> String? {
        let key = "\(family)#\(weightToken(weight))"
        if let cached = nameCache[key] { return cached.isEmpty ? nil : cached }
        let names = UIFont.fontNames(forFamilyName: family)
        guard !names.isEmpty else { return nil }
        var resolved = names.first
        for token in preferredTokens(for: weight) {
            if let match = names.first(where: { $0.range(of: token, options: .caseInsensitive) != nil }) {
                resolved = match
                break
            }
        }
        nameCache[key] = resolved ?? ""
        return resolved
    }

    static func font(for family: AppFontFamily, size: CGFloat, weight: Font.Weight,
                     design: Font.Design = .default) -> Font {
        let scaled = scaledSize(size)
        let key = FontKey(family: family, size: size, weight: weight, design: design, scaledSize: scaled)
        if let cached = fontCache[key] { return cached }

        let resolved: Font
        if design != .default {
            resolved = .system(size: scaled, weight: weight, design: design)
        } else if let familyName = familyName(for: family),
                  let name = postScriptName(family: familyName, weight: weight) {
            if familyName.hasPrefix("PingFang") {
                resolved = .system(size: scaled, weight: weight)
            } else {
                resolved = .custom(name, size: size, relativeTo: .body)
            }
        } else {
            resolved = .system(size: scaled, weight: weight)
        }
        fontCache[key] = resolved
        return resolved
    }

    static func scaledSize(_ size: CGFloat) -> CGFloat {
        UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
    }

    static func previewFont(for family: AppFontFamily, size: CGFloat, weight: Font.Weight) -> Font {
        guard let familyName = presetFamilyName(for: family),
              let name = postScriptName(family: familyName, weight: weight) else {
            return .system(size: size, weight: weight)
        }
        if familyName.hasPrefix("PingFang") {
            return .system(size: size, weight: weight)
        }
        return .custom(name, size: size)
    }

    static func metrics(for style: Font.TextStyle) -> (size: CGFloat, weight: Font.Weight) {
        switch style {
        case .largeTitle: return (34, .bold)
        case .title: return (28, .regular)
        case .title2: return (22, .regular)
        case .title3: return (20, .regular)
        case .headline: return (17, .semibold)
        case .subheadline: return (15, .regular)
        case .body: return (17, .regular)
        case .callout: return (16, .regular)
        case .footnote: return (13, .regular)
        case .caption: return (12, .regular)
        case .caption2: return (11, .regular)
        @unknown default: return (17, .regular)
        }
    }

    static func uiFont(for family: AppFontFamily, size: CGFloat, weight: UIFont.Weight) -> UIFont {
        guard let familyName = familyName(for: family),
              let name = postScriptName(family: familyName, weight: swiftUIWeight(weight)),
              let font = UIFont(name: name, size: size) else {
            return .systemFont(ofSize: size, weight: weight)
        }
        return font
    }

    private static func swiftUIWeight(_ weight: UIFont.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }

    private static func weightToken(_ weight: Font.Weight) -> String {
        switch weight {
        case .ultraLight: return "ultraLight"
        case .thin: return "thin"
        case .light: return "light"
        case .medium: return "medium"
        case .semibold: return "semibold"
        case .bold: return "bold"
        case .heavy: return "heavy"
        case .black: return "black"
        default: return "regular"
        }
    }

    private static func preferredTokens(for weight: Font.Weight) -> [String] {
        switch weight {
        case .ultraLight, .thin:
            return ["UltraLight", "Thin", "Light", "Regular"]
        case .light:
            return ["Light", "Thin", "Regular"]
        case .medium:
            return ["Medium", "Regular", "Semibold", "Bold"]
        case .semibold:
            return ["Semibold", "SemiBold", "Bold", "Medium", "Regular"]
        case .bold:
            return ["Bold", "Semibold", "SemiBold", "Black", "Heavy", "Medium"]
        case .heavy, .black:
            return ["Black", "Heavy", "Bold", "Semibold", "SemiBold"]
        default:
            return ["Regular", "Book", "Normal", "Medium", "Light"]
        }
    }
}

extension Font {
    @MainActor
    static func app(size: CGFloat, weight: Font.Weight = .regular,
                    design: Font.Design = .default) -> Font {
        AppFontResolver.font(for: AppFontResolver.activeFamily, size: size,
                             weight: weight, design: design)
    }

    @MainActor
    static func app(_ style: Font.TextStyle) -> Font {
        guard AppFontResolver.activeFamily.hasNativeFont else {
            return .system(style)
        }
        let metrics = AppFontResolver.metrics(for: style)
        return AppFontResolver.font(for: AppFontResolver.activeFamily,
                                    size: metrics.size, weight: metrics.weight)
    }

    @MainActor
    static func appPreview(_ family: AppFontFamily, size: CGFloat, weight: Font.Weight = .regular) -> Font {
        AppFontResolver.previewFont(for: family, size: size, weight: weight)
    }
}

extension UIFont {
    @MainActor
    static func app(size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        AppFontResolver.uiFont(for: AppFontResolver.activeFamily, size: size, weight: weight)
    }
}
