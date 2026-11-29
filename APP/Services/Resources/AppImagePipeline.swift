import Nuke
import SwiftUI
import UIKit

enum AppImagePipeline {
    static let diskSizeLimit = 128 * 1024 * 1024
    static let memoryCostLimit = 96 * 1024 * 1024
    static let previewDimension: CGFloat = 100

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
        }
    }

    static func request(
        url: URL,
        pointSize: CGSize,
        contentMode: ContentMode
    ) -> ImageRequest {
        ImageRequest(url: url, processors: [resize(pointSize, contentMode)])
    }

    static func previewRequest(url: URL) -> ImageRequest {
        ImageRequest(
            url: url,
            processors: [resize(CGSize(width: previewDimension, height: previewDimension), .fit)],
            priority: .low
        )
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
