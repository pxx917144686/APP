import Foundation
import UIKit
import ImageIO

enum SigningAppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system = ""
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "sign_customize_appearance_system".localized
        case .light: return "sign_customize_appearance_light".localized
        case .dark: return "sign_customize_appearance_dark".localized
        }
    }
}

struct SigningCustomization: Sendable {
    static let minimumOSOptions = ["12.0", "13.0", "14.0", "15.0", "16.0", "17.0", "18.0", "26.0", "27.0"]

    var iconData: Data?
    var appearance: SigningAppAppearance = .system
    var minimumOS: String = ""
    var fileSharing = false
    var documentBrowser = false
    var proMotion = false
    var gameMode = false
    var ipadFullScreen = false
    var removeURLSchemes = false

    var isDefault: Bool {
        iconData == nil
            && appearance == .system
            && minimumOS.isEmpty
            && !fileSharing
            && !documentBrowser
            && !proMotion
            && !gameMode
            && !ipadFullScreen
            && !removeURLSchemes
    }

    var enabledOptionCount: Int {
        var count = 0
        if iconData != nil { count += 1 }
        if appearance != .system { count += 1 }
        if !minimumOS.isEmpty { count += 1 }
        if fileSharing { count += 1 }
        if documentBrowser { count += 1 }
        if proMotion { count += 1 }
        if gameMode { count += 1 }
        if ipadFullScreen { count += 1 }
        if removeURLSchemes { count += 1 }
        return count
    }
}

enum SigningCustomizer {
    private static let iconBaseName = "SignIcon"

    static func apply(
        to appURL: URL,
        customization: SigningCustomization,
        displayName: String,
        onUpdate: @escaping @Sendable (SigningUpdate) -> Void
    ) throws {
        guard !customization.isDefault else { return }

        let infoURL = appURL.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              var plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw SigningEngineError.customizeFailed("Info.plist")
        }

        if customization.fileSharing {
            plist["UIFileSharingEnabled"] = true
        }
        if customization.documentBrowser {
            plist["UISupportsDocumentBrowser"] = true
        }
        if customization.proMotion {
            plist["CADisableMinimumFrameDurationOnPhone"] = true
        }
        if customization.gameMode {
            plist["GCSupportsGameMode"] = true
        }
        if customization.ipadFullScreen {
            plist["UIRequiresFullScreen"] = true
        }
        if customization.removeURLSchemes {
            plist.removeValue(forKey: "CFBundleURLTypes")
        }
        if !customization.minimumOS.isEmpty {
            plist["MinimumOSVersion"] = customization.minimumOS
        }
        if !customization.appearance.rawValue.isEmpty {
            plist["UIUserInterfaceStyle"] = customization.appearance.rawValue
        }

        if let iconData = customization.iconData {
            try applyIcon(iconData, to: appURL, plist: &plist)
            onUpdate(SigningUpdate(progress: 0.34, text: "customize  icon  \(iconBaseName)", level: .info))
        }

        let output = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try output.write(to: infoURL, options: .atomic)

        let originalName = (plist["CFBundleDisplayName"] as? String) ?? (plist["CFBundleName"] as? String) ?? ""
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty, trimmedName != originalName {
            syncLocalizedNames(appURL: appURL, displayName: trimmedName)
        }

        onUpdate(SigningUpdate(progress: 0.35, text: "customize  \(customization.enabledOptionCount) option(s)", level: .success))
    }

    private static func applyIcon(_ data: Data, to appURL: URL, plist: inout [String: Any]) throws {
        let variants: [(name: String, side: CGFloat)] = [
            ("SignIcon60x60@2x.png", 120),
            ("SignIcon60x60@3x.png", 180),
            ("SignIcon76x76@2x~ipad.png", 152),
            ("SignIcon83.5x83.5@2x~ipad.png", 167)
        ]

        var written = 0
        for variant in variants {
            guard let png = iconPNG(from: data, side: variant.side) else { continue }
            try png.write(to: appURL.appendingPathComponent(variant.name), options: .atomic)
            written += 1
        }
        guard written > 0 else {
            throw SigningEngineError.customizeFailed("icon")
        }

        let primary: [String: Any] = [
            "CFBundleIconFiles": ["\(iconBaseName)60x60"],
            "CFBundleIconName": iconBaseName
        ]
        let primaryPad: [String: Any] = [
            "CFBundleIconFiles": ["\(iconBaseName)60x60", "\(iconBaseName)76x76"],
            "CFBundleIconName": iconBaseName
        ]
        plist["CFBundleIcons"] = ["CFBundlePrimaryIcon": primary]
        plist["CFBundleIcons~ipad"] = ["CFBundlePrimaryIcon": primaryPad]
    }

    private static func iconPNG(from data: Data, side: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: Int(side)
              ] as CFDictionary) else {
            return nil
        }

        let pixels = Int(side)
        guard let context = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(UIColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = .high

        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let scale = max(side / width, side / height)
        let drawSize = CGSize(width: width * scale, height: height * scale)
        context.draw(image, in: CGRect(
            x: (side - drawSize.width) / 2,
            y: (side - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        ))

        guard let output = context.makeImage() else { return nil }
        return UIImage(cgImage: output).pngData()
    }

    private static func syncLocalizedNames(appURL: URL, displayName: String) {
        let fileManager = FileManager.default
        guard let items = try? fileManager.contentsOfDirectory(at: appURL, includingPropertiesForKeys: nil) else {
            return
        }
        for directory in items where directory.pathExtension == "lproj" {
            let stringsURL = directory.appendingPathComponent("InfoPlist.strings")
            guard fileManager.fileExists(atPath: stringsURL.path),
                  let entries = NSMutableDictionary(contentsOf: stringsURL) else {
                continue
            }
            entries["CFBundleDisplayName"] = displayName
            entries.write(to: stringsURL, atomically: true)
        }
    }
}
