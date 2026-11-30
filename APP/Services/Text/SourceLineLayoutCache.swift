import Foundation
import UIKit

enum SourceLineLayoutCache {
    private static let cache = NSCache<NSString, NSArray>()
    private static let lineCache = NSCache<NSString, NSNumber>()

    private static func lineKey(_ text: String, width: CGFloat, font: UIFont) -> NSString {
        "\(text.count)|\(text.hashValue)|\(Int(width.rounded()))|\(font.pointSize)" as NSString
    }

    static func key(_ identifier: String, width: CGFloat, isDark: Bool) -> NSString {
        "\(identifier)|\(Int(width.rounded()))|\(isDark)" as NSString
    }

    static func cachedHeights(for key: NSString, count: Int) -> [CGFloat]? {
        guard let values = cache.object(forKey: key) as? [CGFloat], values.count == count else {
            return nil
        }
        return values
    }

    static func precompute(_ lines: [String], font: UIFont, width: CGFloat, key: NSString) async -> [CGFloat] {
        if let values = cachedHeights(for: key, count: lines.count) {
            return values
        }

        let result = await Task.detached(priority: .userInitiated) { () -> [CGFloat] in
            let contentStorage = NSTextContentStorage()
            let layoutManager = NSTextLayoutManager()
            let textContainer = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
            textContainer.lineFragmentPadding = 0
            layoutManager.textContainer = textContainer
            contentStorage.addTextLayoutManager(layoutManager)

            let attributes: [NSAttributedString.Key: Any] = [.font: font]
            var heights: [CGFloat] = []
            heights.reserveCapacity(lines.count)

            for line in lines {
                let detailKey = lineKey(line, width: width, font: font)
                if let cached = lineCache.object(forKey: detailKey) {
                    heights.append(cached.doubleValue)
                    continue
                }

                contentStorage.attributedString = NSAttributedString(
                    string: line.isEmpty ? " " : line,
                    attributes: attributes
                )
                layoutManager.ensureLayout(for: contentStorage.documentRange)
                let height = max(16, ceil(layoutManager.usageBoundsForTextContainer.height) + 2)
                lineCache.setObject(NSNumber(value: height), forKey: detailKey)
                heights.append(height)
            }

            return heights
        }.value

        cache.setObject(result as NSArray, forKey: key)
        return result
    }
}
