import Metal
import UIKit

final class IslandGenieRenderer {
    static let shared: IslandGenieRenderer? = IslandGenieRenderer()

    let device: MTLDevice
    let queue: MTLCommandQueue
    let sampler: MTLSamplerState

    private let pipeline: MTLRenderPipelineState
    private let placeholder: MTLTexture

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = Self.makeLibrary(device: device),
              let vertex = library.makeFunction(name: "islandGenieVertex"),
              let fragment = library.makeFunction(name: "islandGenieFragment")
        else {
            return nil
        }

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge

        let placeholderDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 1,
            height: 1,
            mipmapped: false
        )

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        let attachment = descriptor.colorAttachments[0]
        attachment?.pixelFormat = .bgra8Unorm
        attachment?.isBlendingEnabled = true
        attachment?.rgbBlendOperation = .add
        attachment?.alphaBlendOperation = .add
        attachment?.sourceRGBBlendFactor = .one
        attachment?.sourceAlphaBlendFactor = .one
        attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor),
              let placeholder = device.makeTexture(descriptor: placeholderDescriptor),
              let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
        else {
            return nil
        }

        self.device = device
        self.queue = queue
        self.sampler = sampler
        self.placeholder = placeholder
        self.pipeline = pipeline
    }

    private static func makeLibrary(device: MTLDevice) -> MTLLibrary? {
        if let library = device.makeDefaultLibrary(),
           library.makeFunction(name: "islandGenieVertex") != nil,
           library.makeFunction(name: "islandGenieFragment") != nil {
            return library
        }
        guard let url = Bundle.main.url(forResource: "IslandGenieShadersSource", withExtension: "txt"),
              let source = try? String(contentsOf: url, encoding: .utf8),
              let library = try? device.makeLibrary(source: source, options: nil),
              library.makeFunction(name: "islandGenieVertex") != nil,
              library.makeFunction(name: "islandGenieFragment") != nil
        else {
            return nil
        }
        return library
    }

    func makeTexture(image: UIImage, mipmapped: Bool) -> MTLTexture? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerRow = width * 4
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else {
            return nil
        }

        // Metal 纹理行 0 对应采样坐标 v=0，着色器用 v=0 取卡片顶部，
        // 因此不做 CG 翻转，直接按位图原样上传（否则出来的卡片是倒的）。
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let data = context.data else { return nil }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: mipmapped
        )
        descriptor.usage = .shaderRead

        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: data,
            bytesPerRow: bytesPerRow
        )

        if mipmapped,
           let buffer = queue.makeCommandBuffer(),
           let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            buffer.commit()
        }

        return texture
    }

    func draw(
        uniforms: IslandGenieUniforms,
        texture: MTLTexture?,
        region: CGRect,
        layer: CAMetalLayer
    ) {
        guard let drawable = layer.nextDrawable(),
              let buffer = queue.makeCommandBuffer()
        else {
            return
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        var values = uniforms
        let length = MemoryLayout<IslandGenieUniforms>.stride
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&values, length: length, index: 0)
        encoder.setFragmentBytes(&values, length: length, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setFragmentTexture(texture ?? placeholder, index: 0)

        if let scissor = scissorRect(for: region, drawable: drawable.texture, scale: layer.contentsScale) {
            encoder.setScissorRect(scissor)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    private func scissorRect(for region: CGRect, drawable: MTLTexture, scale: CGFloat) -> MTLScissorRect? {
        let limit = CGRect(x: 0, y: 0, width: drawable.width, height: drawable.height)
        let scaled = CGRect(
            x: region.minX * scale,
            y: region.minY * scale,
            width: region.width * scale,
            height: region.height * scale
        ).integral.intersection(limit)
        guard !scaled.isNull, scaled.width >= 1, scaled.height >= 1 else { return nil }
        return MTLScissorRect(
            x: Int(scaled.minX),
            y: Int(scaled.minY),
            width: Int(scaled.width),
            height: Int(scaled.height)
        )
    }
}
