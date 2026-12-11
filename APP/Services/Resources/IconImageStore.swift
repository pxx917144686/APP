import Nuke
import UIKit

final class IconImageStore {
    static let shared = IconImageStore()

    private final class Box {
        let image: UIImage
        init(_ image: UIImage) { self.image = image }
    }

    private static let renderQueue = DispatchQueue(
        label: "app.icon.render",
        qos: .userInitiated,
        attributes: .concurrent
    )

    private let cache = NSCache<NSString, Box>()
    private let lock = NSLock()
    private var pending: [String: [(UIImage?) -> Void]] = [:]

    private init() {
        cache.countLimit = 512
        cache.totalCostLimit = 48 * 1024 * 1024
    }

    private func cacheKey(_ url: URL, _ pointSize: CGSize, _ cornerRadius: CGFloat) -> String {
        "\(url.absoluteString)|\(Int(pointSize.width))x\(Int(pointSize.height))|\(Int(cornerRadius * 100))"
    }

    func cachedImage(for url: URL, pointSize: CGSize, cornerRadius: CGFloat) -> UIImage? {
        cache.object(forKey: cacheKey(url, pointSize, cornerRadius) as NSString)?.image
    }

    func image(
        for url: URL,
        pointSize: CGSize,
        cornerRadius: CGFloat,
        completion: @escaping (UIImage?) -> Void
    ) {
        let key = cacheKey(url, pointSize, cornerRadius)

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

        let scale = UIScreen.main.scale
        let pixelSize = CGSize(
            width: (pointSize.width * scale).rounded(),
            height: (pointSize.height * scale).rounded()
        )

        Task.detached(priority: .userInitiated) { [weak self] in
            let rendered = await Self.load(
                url: url,
                pixelSize: pixelSize,
                cornerRadius: cornerRadius * scale,
                scale: scale
            )
            self?.deliver(rendered, for: key)
        }
    }

    func prefetch(_ urls: [URL], pointSize: CGSize, cornerRadius: CGFloat) {
        for url in urls {
            image(for: url, pointSize: pointSize, cornerRadius: cornerRadius) { _ in }
        }
    }

    private func deliver(_ image: UIImage?, for key: String) {
        if let image, let cgImage = image.cgImage {
            let cost = cgImage.bytesPerRow * cgImage.height
            cache.setObject(Box(image), forKey: key as NSString, cost: cost)
        }

        lock.lock()
        let waiters = pending.removeValue(forKey: key) ?? []
        lock.unlock()

        guard !waiters.isEmpty else { return }
        DispatchQueue.main.async {
            waiters.forEach { $0(image) }
        }
    }

    private static func load(
        url: URL,
        pixelSize: CGSize,
        cornerRadius: CGFloat,
        scale: CGFloat
    ) async -> UIImage? {
        guard let data = try? await ImagePipeline.shared.data(for: ImageRequest(url: url)).0 else {
            return nil
        }
        return await withCheckedContinuation { continuation in
            renderQueue.async {
                continuation.resume(returning: render(
                    data: data,
                    pixelSize: pixelSize,
                    cornerRadius: cornerRadius,
                    scale: scale
                ))
            }
        }
    }

    private static func render(
        data: Data,
        pixelSize: CGSize,
        cornerRadius: CGFloat,
        scale: CGFloat
    ) -> UIImage? {
        let maxPixel = max(pixelSize.width, pixelSize.height) * 1.3
        guard let source = AppImageDownsampler.downsampledImage(from: data, maxPixel: maxPixel),
              let cgImage = source.cgImage else {
            return nil
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
        let rendered = renderer.image { context in
            let rect = CGRect(origin: .zero, size: pixelSize)
            if cornerRadius > 0 {
                UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius).addClip()
            }
            let sourceSize = CGSize(width: cgImage.width, height: cgImage.height)
            let ratio = max(rect.width / sourceSize.width, rect.height / sourceSize.height)
            let drawSize = CGSize(
                width: sourceSize.width * ratio,
                height: sourceSize.height * ratio
            )
            context.cgContext.interpolationQuality = .high
            context.cgContext.draw(cgImage, in: CGRect(
                x: (rect.width - drawSize.width) / 2,
                y: (rect.height - drawSize.height) / 2,
                width: drawSize.width,
                height: drawSize.height
            ))
        }

        guard let result = rendered.cgImage else { return nil }
        return UIImage(cgImage: result, scale: scale, orientation: .up)
    }
}
