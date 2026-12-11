import Foundation
import UIKit

final class SigningHistoryIconStore {
    static let shared = SigningHistoryIconStore()

    private final class Box {
        let image: UIImage
        init(_ image: UIImage) {
            self.image = image
        }
    }

    private let cache = NSCache<NSString, Box>()
    private let lock = NSLock()
    private var pending: [String: [(UIImage?) -> Void]] = [:]

    private init() {
        cache.countLimit = 256
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    func cachedImage(for url: URL) -> UIImage? {
        cache.object(forKey: Self.key(for: url) as NSString)?.image
    }

    func image(for url: URL, completion: @escaping (UIImage?) -> Void) {
        let key = Self.key(for: url)
        if let hit = cache.object(forKey: key as NSString) {
            completion(hit.image)
            return
        }

        lock.lock()
        if pending[key] != nil {
            pending[key]?.append(completion)
            lock.unlock()
            return
        }
        pending[key] = [completion]
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async {
            let image = Self.extractImage(from: url)
            self.deliver(image, for: key)
        }
    }

    private func deliver(_ image: UIImage?, for key: String) {
        if let image, let cgImage = image.cgImage {
            cache.setObject(Box(image), forKey: key as NSString, cost: cgImage.bytesPerRow * cgImage.height)
        }

        lock.lock()
        let waiters = pending.removeValue(forKey: key) ?? []
        lock.unlock()

        guard !waiters.isEmpty else { return }
        DispatchQueue.main.async {
            waiters.forEach { $0(image) }
        }
    }

    private static func key(for url: URL) -> String {
        url.absoluteString
    }

    private static func extractImage(from url: URL) -> UIImage? {
        guard let reader = ZipReader(url: url),
              let plist = reader.entries.first(where: isAppInfo),
              let plistData = reader.data(for: plist),
              let info = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            return nil
        }

        let parts = plist.filename.split(separator: "/")
        guard parts.count == 3 else { return nil }
        let appPath = "\(parts[0])/\(parts[1])/"

        var names: [String] = []
        if let file = info["CFBundleIconFile"] as? String {
            names.append(file)
        }
        names += info["CFBundleIconFiles"] as? [String] ?? []
        for dictionaryKey in ["CFBundleIcons~ipad", "CFBundleIcons"] {
            if let primary = (info[dictionaryKey] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any] {
                names += primary["CFBundleIconFiles"] as? [String] ?? []
                if let asset = primary["CFBundleIconName"] as? String {
                    names.append(asset)
                }
            }
        }

        let suffixes = ["@3x.png", "@3x~iphone.png", "@2x~ipad.png", "@2x.png", "@2x~iphone.png", "~ipad.png", "~iphone.png", ".png"]
        var best: ZipEntry?
        for name in names {
            let base = name.lowercased().hasSuffix(".png") ? String(name.dropLast(4)) : name
            for suffix in suffixes {
                guard let entry = reader.entry(named: appPath + base + suffix),
                      !entry.isDirectory,
                      entry.uncompressedSize > 0,
                      entry.uncompressedSize <= 8 * 1024 * 1024 else { continue }
                if best.map({ entry.uncompressedSize > $0.uncompressedSize }) ?? true {
                    best = entry
                }
                break
            }
        }

        guard let entry = best, let png = reader.data(for: entry) else { return nil }
        return AppImageDownsampler.downsampledImage(from: png, maxPixel: 96)
    }

    private static func isAppInfo(_ entry: ZipEntry) -> Bool {
        let parts = entry.filename.split(separator: "/")
        return parts.count == 3
            && parts[0] == "Payload"
            && parts[1].hasSuffix(".app")
            && parts[2] == "Info.plist"
    }
}
