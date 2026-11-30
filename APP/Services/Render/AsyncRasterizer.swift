import CoreGraphics
import Foundation
import os
import QuartzCore
import SwiftUI
import UIKit

final class FrameCommitScheduler {
    static let shared = FrameCommitScheduler()

    private var link: CADisplayLink?
    private var blocks: [() -> Void] = []

    func commit(_ block: @escaping () -> Void) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.commit(block)
            }
            return
        }

        blocks.append(block)
        guard link == nil else { return }

        let displayLink = CADisplayLink(target: self, selector: #selector(tick(_:)))
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
    }

    @objc private func tick(_ displayLink: CADisplayLink) {
        guard !blocks.isEmpty else {
            displayLink.invalidate()
            link = nil
            return
        }

        let batch = blocks
        blocks.removeAll(keepingCapacity: true)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for block in batch {
            block()
        }
        CATransaction.commit()
    }
}

struct RasterSpec {
    var key: String
    var pointSize: CGSize
    var scale: CGFloat
    var cornerRadius: CGFloat
    var borderWidth: CGFloat
    var borderColor: CGColor?
    var contentMode: ContentMode
    var aspectRatio: CGFloat?
}

enum AsyncRasterizer {
    private static let queue = AppQoS.workQueue("app.render.async", concurrent: true)

    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 320
        return cache
    }()

    private static let state = OSAllocatedUnfairLock<[String: [(CGImage?) -> Void]]>(initialState: [:])

    static func cached(_ key: String) -> CGImage? {
        cache.object(forKey: key as NSString)
    }

    static func rasterize(
        image: UIImage,
        spec: RasterSpec,
        completion: @escaping (CGImage?) -> Void
    ) {
        if let hit = cache.object(forKey: spec.key as NSString) {
            completion(hit)
            return
        }

        let shouldStart = state.withLock { inflight -> Bool in
            if inflight[spec.key] != nil {
                inflight[spec.key]?.append(completion)
                return false
            }
            inflight[spec.key] = [completion]
            return true
        }
        guard shouldStart else { return }

        guard let source = image.cgImage else {
            finish(spec.key, nil)
            return
        }

        queue.async {
            let result = render(source: source, spec: spec)
            if let result {
                cache.setObject(result, forKey: spec.key as NSString)
            }
            FrameCommitScheduler.shared.commit {
                finish(spec.key, result)
            }
        }
    }

    private static func finish(_ key: String, _ image: CGImage?) {
        let handlers = state.withLock { inflight -> [(CGImage?) -> Void] in
            let handlers = inflight.removeValue(forKey: key) ?? []
            return handlers
        }
        for handler in handlers {
            handler(image)
        }
    }

    private static func render(source: CGImage, spec: RasterSpec) -> CGImage? {
        guard let canvas = IOSurfaceCanvas(size: spec.pointSize, scale: spec.scale) else { return nil }

        canvas.withContext { context, pointSize in
            let width = pointSize.width
            let height = pointSize.height
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            let radius = max(spec.cornerRadius, 0)
            let path = CGPath(
                roundedRect: bounds,
                cornerWidth: min(radius, width / 2),
                cornerHeight: min(radius, height / 2),
                transform: nil
            )

            context.saveGState()
            context.addPath(path)
            context.clip()

            let target = drawRect(
                source: source,
                in: bounds,
                aspectRatio: spec.aspectRatio,
                fill: spec.contentMode == .fill
            )
            context.draw(source, in: target)
            context.restoreGState()

            if spec.borderWidth > 0, let borderColor = spec.borderColor {
                let inset = spec.borderWidth / 2
                let borderRect = bounds.insetBy(dx: inset, dy: inset)
                let borderPath = CGPath(
                    roundedRect: borderRect,
                    cornerWidth: max(min(radius, width / 2) - inset, 0),
                    cornerHeight: max(min(radius, height / 2) - inset, 0),
                    transform: nil
                )
                context.addPath(borderPath)
                context.setStrokeColor(borderColor)
                context.setLineWidth(spec.borderWidth)
                context.strokePath()
            }
        }

        return canvas.makeImage()
    }

    private static func drawRect(
        source: CGImage,
        in bounds: CGRect,
        aspectRatio: CGFloat?,
        fill: Bool
    ) -> CGRect {
        let imageWidth = CGFloat(source.width)
        let imageHeight = CGFloat(source.height)
        guard imageWidth > 0, imageHeight > 0 else { return bounds }

        var box = bounds
        if let aspectRatio, aspectRatio > 0, bounds.height > 0 {
            let current = bounds.width / bounds.height
            if current > aspectRatio {
                box.size.width = bounds.height * aspectRatio
            } else {
                box.size.height = bounds.width / aspectRatio
            }
            box.origin.x = bounds.midX - box.width / 2
            box.origin.y = bounds.midY - box.height / 2
        }

        let imageRatio = imageWidth / imageHeight
        let boxRatio = box.width / box.height

        let scaleX: CGFloat
        let scaleY: CGFloat
        if fill {
            if imageRatio > boxRatio {
                scaleY = box.height
                scaleX = scaleY * imageRatio
            } else {
                scaleX = box.width
                scaleY = scaleX / imageRatio
            }
        } else {
            if imageRatio > boxRatio {
                scaleX = box.width
                scaleY = scaleX / imageRatio
            } else {
                scaleY = box.height
                scaleX = scaleY * imageRatio
            }
        }

        return CGRect(
            x: box.midX - scaleX / 2,
            y: box.midY - scaleY / 2,
            width: scaleX,
            height: scaleY
        )
    }
}
