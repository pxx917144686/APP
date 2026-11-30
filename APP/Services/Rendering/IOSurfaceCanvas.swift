import CoreVideo
import IOSurface
import Metal
import QuartzCore
import UIKit

final class IOSurfaceCanvas {
    let surface: IOSurface
    let pixelWidth: Int
    let pixelHeight: Int
    let scale: CGFloat
    let pointSize: CGSize

    private let bytesPerRow: Int
    private let byteCount: Int
    private let colorSpace: CGColorSpace
    private let bitmapInfo: CGBitmapInfo
    private let context: CGContext

    var pixelSize: CGSize {
        CGSize(width: pixelWidth, height: pixelHeight)
    }

    init?(size: CGSize, scale: CGFloat) {
        let resolvedScale = max(scale, 1)
        let width = Int((size.width * resolvedScale).rounded(.up))
        let height = Int((size.height * resolvedScale).rounded(.up))
        guard width > 1, height > 1, width <= 8192, height <= 8192 else { return nil }

        let row = ((width * 4) + 63) & ~63
        let properties: [CFString: Any] = [
            kIOSurfaceWidth: width,
            kIOSurfaceHeight: height,
            kIOSurfaceBytesPerElement: 4,
            kIOSurfaceBytesPerRow: row,
            kIOSurfaceAllocSize: row * height,
            kIOSurfacePixelFormat: kCVPixelFormatType_32BGRA
        ]

        guard let surface = IOSurfaceCreate(properties as CFDictionary) else { return nil }
        guard let base = IOSurfaceGetBaseAddress(surface) as UnsafeMutableRawPointer? else { return nil }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let context = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: row,
            space: space,
            bitmapInfo: info.rawValue
        ) else { return nil }

        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.interpolationQuality = .high

        self.surface = surface
        self.pixelWidth = width
        self.pixelHeight = height
        self.scale = resolvedScale
        self.pointSize = CGSize(width: CGFloat(width) / resolvedScale, height: CGFloat(height) / resolvedScale)
        self.bytesPerRow = row
        self.byteCount = row * height
        self.colorSpace = space
        self.bitmapInfo = info
        self.context = context
    }

    func withContext(_ body: (CGContext, CGSize) -> Void) {
        guard IOSurfaceLock(surface, [], nil) == 0 else { return }
        context.saveGState()
        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: scale, y: -scale)
        body(context, pointSize)
        context.restoreGState()
        context.flush()
        IOSurfaceUnlock(surface, [], nil)
    }

    func draw(_ body: (CGContext, CGSize) -> Void) {
        withContext(body)
    }

    func makeTexture(device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: pixelWidth,
            height: pixelHeight,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0)
    }

    func makeImage() -> CGImage? {
        guard let base = IOSurfaceGetBaseAddress(surface) as UnsafeMutableRawPointer? else { return nil }
        let retained = Unmanaged.passRetained(surface)
        guard let provider = CGDataProvider(
            dataInfo: retained.toOpaque(),
            data: base,
            size: byteCount,
            releaseData: { info, _, _ in
                guard let info else { return }
                Unmanaged<IOSurface>.fromOpaque(info).release()
            }
        ) else {
            retained.release()
            return nil
        }
        return CGImage(
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
