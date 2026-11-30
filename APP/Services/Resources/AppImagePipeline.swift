import Nuke
import SwiftUI
import UIKit

enum AppImagePipeline {
    static let diskSizeLimit = 128 * 1024 * 1024
    static let memoryCostLimit = 96 * 1024 * 1024
    static let previewDimension: CGFloat = 100

    private final class RequestBox {
        let request: ImageRequest
        init(_ request: ImageRequest) { self.request = request }
    }

    private static let requestCache: NSCache<NSString, RequestBox> = {
        let cache = NSCache<NSString, RequestBox>()
        cache.countLimit = 1024
        return cache
    }()

    private static let previewCache: NSCache<NSString, RequestBox> = {
        let cache = NSCache<NSString, RequestBox>()
        cache.countLimit = 1024
        return cache
    }()

    static func install() {
        var configuration = ImagePipeline.Configuration.withDataCache(
            name: "AppImageCache",
            sizeLimit: diskSizeLimit
        )
        configuration.imageCache = ImageCache(costLimit: memoryCostLimit, countLimit: 512)
        configuration.isProgressiveDecodingEnabled = true
        configuration.isResumableDataEnabled = true
        configuration.dataCachePolicy = .storeOriginalData
        ImagePipeline.shared = ImagePipeline(configuration: configuration)

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { _ in
            ImagePipeline.shared.cache.removeAll(caches: [.memory])
            requestCache.removeAllObjects()
            previewCache.removeAllObjects()
        }
    }

    static func request(
        url: URL,
        pointSize: CGSize,
        contentMode: ContentMode
    ) -> ImageRequest {
        let key = "\(url.absoluteString)|\(Int(pointSize.width.rounded()))x\(Int(pointSize.height.rounded()))|\(contentMode == .fit ? "fit" : "fill")" as NSString
        if let box = requestCache.object(forKey: key) { return box.request }
        let request = ImageRequest(url: url, processors: [resize(pointSize, contentMode)])
        requestCache.setObject(RequestBox(request), forKey: key)
        return request
    }

    static func previewRequest(url: URL) -> ImageRequest {
        let key = url.absoluteString as NSString
        if let box = previewCache.object(forKey: key) { return box.request }
        let request = ImageRequest(
            url: url,
            processors: [resize(CGSize(width: previewDimension, height: previewDimension), .fit)],
            priority: .low
        )
        previewCache.setObject(RequestBox(request), forKey: key)
        return request
    }

    static func cachedImage(for request: ImageRequest) -> UIImage? {
        ImagePipeline.shared.cache.cachedImage(for: request, caches: [.memory])?.image
    }

    static func loadImage(for request: ImageRequest) async -> UIImage? {
        try? await ImagePipeline.shared.image(for: request)
    }

    private static func resize(_ pointSize: CGSize, _ contentMode: ContentMode) -> ImageProcessors.Resize {
        ImageProcessors.Resize(
            size: pointSize,
            unit: .points,
            contentMode: contentMode == .fit ? .aspectFit : .aspectFill,
            crop: contentMode == .fill
        )
    }
}
