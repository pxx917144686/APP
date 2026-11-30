import SwiftUI
import UIKit
import MetalKit
import simd

enum EDRSupport {
    static func headroom(for view: UIView) -> CGFloat {
        let screen = view.window?.screen ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .compactMap(\.screen)
            .first
        return max(1, screen?.potentialEDRHeadroom ?? 1)
    }

    static func glowStrength(for view: UIView, scale: CGFloat) -> Float {
        Float(min(headroom(for: view) - 1, 1.2) * scale)
    }

    static var isDisplayCapable: Bool {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .compactMap(\.screen)
            .first
        return (screen?.potentialEDRHeadroom ?? 1) > 1.05
    }

    @discardableResult
    static func configure(_ view: MTKView, enabled: Bool) -> Bool {
        guard let layer = view.layer as? CAMetalLayer else { return false }
        let wantsEDR = enabled && headroom(for: view) > 1.05
        if wantsEDR {
            let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
            if layer.colorspace != linear {
                layer.colorspace = linear
            }
        } else if layer.colorspace != nil {
            layer.colorspace = nil
        }
        if layer.wantsExtendedDynamicRangeContent != wantsEDR {
            layer.wantsExtendedDynamicRangeContent = wantsEDR
        }
        return wantsEDR
    }
}

struct BackdropUniforms {
    var base: SIMD4<Float> = .zero
    var accent: SIMD4<Float> = .zero
    var cyan: SIMD4<Float> = .zero
    var blue: SIMD4<Float> = .zero
    var depthTop: SIMD4<Float> = .zero
    var depthBottom: SIMD4<Float> = .zero
    var topLight: SIMD4<Float> = .zero
    var bottomShade: SIMD4<Float> = .zero
    var geometry: SIMD4<Float> = .zero
    var params: SIMD4<Float> = .zero
}

private let backdropShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct VOut {
    float4 position [[position]];
    float2 uv;
};

struct Uniforms {
    float4 base;
    float4 accent;
    float4 cyan;
    float4 blue;
    float4 depthTop;
    float4 depthBottom;
    float4 topLight;
    float4 bottomShade;
    float4 geometry;
    float4 params;
};

vertex VOut backdrop_vertex(uint vid [[vertex_id]]) {
    float2 pos[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
    float2 uvs[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
    VOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

static float cloud_profile(float t) {
    if (t <= 0.0) return 1.0;
    if (t >= 1.0) return 0.0;
    if (t < 0.36) return mix(1.0, 0.82, t / 0.36);
    if (t < 0.66) return mix(0.82, 0.42, (t - 0.36) / 0.30);
    if (t < 0.88) return mix(0.42, 0.12, (t - 0.66) / 0.22);
    return mix(0.12, 0.0, (t - 0.88) / 0.12);
}

static float4 blend_over(float4 dst, float4 src) {
    return float4(src.rgb * src.a + dst.rgb * (1.0 - src.a), 1.0);
}

static float3 srgb_to_linear(float3 c) {
    float3 low = c / 12.92;
    float3 high = pow((c + 0.055) / 1.055, 2.4);
    return select(high, low, c <= 0.04045);
}

fragment float4 backdrop_fragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 uv = in.uv;
    float2 size = max(u.geometry.xy, float2(1.0, 1.0));
    float strength = u.geometry.z;
    float sheen = u.geometry.w;
    float depthMid = u.params.x;
    float topEnd = u.params.y;
    float shadeStart = u.params.z;
    float hdr = u.params.w;

    float glow = 0.0;
    float4 result = float4(u.base.rgb, 1.0);

    if (uv.y < depthMid) {
        float k = depthMid > 0.0 ? uv.y / depthMid : 1.0;
        result = blend_over(result, float4(u.depthTop.rgb, mix(u.depthTop.a, 0.0, k)));
    } else {
        float k = depthMid < 1.0 ? (uv.y - depthMid) / (1.0 - depthMid) : 1.0;
        result = blend_over(result, float4(u.depthBottom.rgb, mix(0.0, u.depthBottom.a, k)));
    }

    if (strength > 0.0) {
        float2 p = uv * size;
        float2 c1 = float2(0.16, 0.30) * size;
        float2 c2 = float2(0.90, 0.52) * size;
        float2 c3 = float2(0.52, 1.05) * size;

        float a1 = cloud_profile(distance(p, c1) / (0.525 * size.x)) * strength;
        float a2 = cloud_profile(distance(p, c2) / (0.430 * size.x)) * strength * 0.55;
        float a3 = cloud_profile(distance(p, c3) / (0.390 * size.x)) * strength * 0.48;

        result = blend_over(result, float4(u.accent.rgb, a1));
        result = blend_over(result, float4(u.cyan.rgb, a2));
        result = blend_over(result, float4(u.blue.rgb, a3));

        glow = max(glow, max(a1, max(a2, a3)) * 1.6);
    }

    if (sheen > 0.0 && topEnd > 0.0) {
        float k = clamp(uv.y / topEnd, 0.0, 1.0);
        float sa = mix(sheen, 0.0, k);
        result = blend_over(result, float4(1.0, 1.0, 1.0, sa));
        glow = max(glow, sa * 0.8);
    }

    if (u.bottomShade.a > 0.0 && shadeStart < 1.0) {
        float k = clamp((uv.y - shadeStart) / (1.0 - shadeStart), 0.0, 1.0);
        result = blend_over(result, float4(u.bottomShade.rgb, u.bottomShade.a * k));
    }

    if (hdr > 0.0) {
        float3 linearColor = srgb_to_linear(result.rgb) + min(glow, 1.0) * hdr;
        return float4(linearColor, 1.0);
    }
    return float4(result.rgb, 1.0);
}
"""

final class BackdropRenderer {
    static let shared = BackdropRenderer()

    private let device = MetalBackdropSupport.device
    private let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?

    var isReady: Bool { pipeline != nil && queue != nil }

    private init() {
        queue = device?.makeCommandQueue()
        guard let device else {
            pipeline = nil
            return
        }

        do {
            let library = try device.makeLibrary(source: backdropShaderSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "backdrop_vertex")
            descriptor.fragmentFunction = library.makeFunction(name: "backdrop_fragment")
            descriptor.colorAttachments[0].pixelFormat = .rgba16Float
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            pipeline = nil
        }
    }

    func draw(in view: MTKView, uniforms: BackdropUniforms) {
        guard let pipeline,
              let queue,
              let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor)
        else { return }

        var values = uniforms
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&values, length: MemoryLayout<BackdropUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

struct MetalBackdropView: UIViewRepresentable {
    let baseColor: Color
    let accentColor: Color
    let cloudColor: Color
    let depthTop: Color
    let depthBottom: Color
    let shadeColor: Color
    let strength: Double
    let sheen: Double
    let depthMid: Double
    let topEnd: Double
    let shadeStart: Double
    var hdrEnabled: Bool = true

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MetalBackdropSupport.device)
        view.colorPixelFormat = .rgba16Float
        view.framebufferOnly = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.enableSetNeedsDisplay = true
        view.isPaused = true
        view.isUserInteractionEnabled = false
        view.layer.isOpaque = false
        view.autoResizeDrawable = false
        view.layer.magnificationFilter = .linear
        (view.layer as? CAMetalLayer)?.maximumDrawableCount = 2
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.update(view: view, config: self)
        view.setNeedsDisplay()
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.delegate = nil
        view.isPaused = true
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MTKViewDelegate {
        private static let renderScale: CGFloat = 0.5

        private var uniforms = BackdropUniforms()
        private var hdrEnabled = true

        func update(view: MTKView, config: MetalBackdropView) {
            var values = BackdropUniforms()
            values.base = Self.rgba(config.baseColor)
            values.accent = Self.rgba(config.accentColor)
            values.cyan = Self.rgba(.cyan)
            values.blue = Self.rgba(config.cloudColor)
            values.depthTop = Self.rgba(config.depthTop)
            values.depthBottom = Self.rgba(config.depthBottom)
            values.topLight = Self.rgba(.white)
            values.bottomShade = Self.rgba(config.shadeColor)
            let size = view.bounds.size
            values.geometry = SIMD4<Float>(Float(size.width), Float(size.height), Float(config.strength), Float(config.sheen))
            values.params = SIMD4<Float>(Float(config.depthMid), Float(config.topEnd), Float(config.shadeStart), 0)
            uniforms = values
            hdrEnabled = config.hdrEnabled
            applyDrawableSize(view)
        }

        func draw(in view: MTKView) {
            applyDrawableSize(view)
            var values = uniforms
            let size = view.bounds.size
            values.geometry.x = Float(size.width)
            values.geometry.y = Float(size.height)
            let edr = EDRSupport.configure(view, enabled: hdrEnabled)
            values.params.w = edr ? EDRSupport.glowStrength(for: view, scale: 2.0) : 0
            BackdropRenderer.shared.draw(in: view, uniforms: values)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        private func applyDrawableSize(_ view: MTKView) {
            let bounds = view.bounds.size
            guard bounds.width > 1, bounds.height > 1 else { return }
            let target = CGSize(
                width: (bounds.width * Self.renderScale).rounded(),
                height: (bounds.height * Self.renderScale).rounded()
            )
            if view.drawableSize != target {
                view.drawableSize = target
            }
        }

        private static func rgba(_ color: Color) -> SIMD4<Float> {
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 1
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
            return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
        }
    }
}

extension MetalBackdropSupport {
    static var isBackdropAccelerationAvailable: Bool {
        device != nil && BackdropRenderer.shared.isReady
    }

    static var isCardAccelerationAvailable: Bool {
        device != nil && CardSurfaceRenderer.shared.isReady
    }
}

struct CardUniforms {
    var fillTop: SIMD4<Float> = .zero
    var fillBottom: SIMD4<Float> = .zero
    var sheen: SIMD4<Float> = .zero
    var specular: SIMD4<Float> = .zero
    var shade: SIMD4<Float> = .zero
    var geometry: SIMD4<Float> = .zero
}

private let cardShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct VOut {
    float4 position [[position]];
    float2 uv;
};

struct CardUniforms {
    float4 fillTop;
    float4 fillBottom;
    float4 sheen;
    float4 specular;
    float4 shade;
    float4 geometry;
};

vertex VOut card_vertex(uint vid [[vertex_id]]) {
    float2 pos[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
    float2 uvs[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
    VOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

static float3 card_srgb_to_linear(float3 c) {
    float3 low = c / 12.92;
    float3 high = pow((c + 0.055) / 1.055, 2.4);
    return select(high, low, c <= 0.04045);
}

static float4 card_over(float4 dst, float4 src) {
    float a = src.a + dst.a * (1.0 - src.a);
    if (a <= 0.0001) return float4(0.0);
    float3 rgb = (src.rgb * src.a + dst.rgb * dst.a * (1.0 - src.a)) / a;
    return float4(rgb, a);
}

fragment float4 card_fragment(VOut in [[stage_in]], constant CardUniforms &u [[buffer(0)]]) {
    float2 uv = in.uv;
    float4 result = float4(mix(u.fillTop.rgb, u.fillBottom.rgb, uv.y),
                           mix(u.fillTop.a, u.fillBottom.a, uv.y));

    float s = u.sheen.a;
    float sa = 0.0;
    if (s > 0.0) {
        if (uv.y < 0.16) sa = mix(s, s * 0.34, uv.y / 0.16);
        else if (uv.y < 0.40) sa = mix(s * 0.34, 0.0, (uv.y - 0.16) / 0.24);
    }
    result = card_over(result, float4(1.0, 1.0, 1.0, sa));

    float sp = u.specular.a;
    if (sp > 0.0) {
        float t = clamp((uv.x + uv.y) * 0.5, 0.0, 1.0);
        float spa = 0.0;
        if (t < 0.24) spa = mix(sp, sp * 0.2, t / 0.24);
        else if (t < 0.54) spa = mix(sp * 0.2, 0.0, (t - 0.24) / 0.30);
        result = card_over(result, float4(1.0, 1.0, 1.0, spa));
    }

    float glow = max(sa * 0.7, spa * 0.5);

    float sh = u.shade.a;
    if (sh > 0.0 && uv.y > 0.55) {
        result = card_over(result, float4(u.shade.rgb, sh * (uv.y - 0.55) / 0.45));
    }

    float hdr = u.geometry.z;
    if (hdr > 0.0) {
        float3 linearColor = card_srgb_to_linear(result.rgb) + min(glow, 1.0) * hdr;
        return float4(linearColor, result.a);
    }
    return result;
}
"""

final class CardSurfaceRenderer {
    static let shared = CardSurfaceRenderer()

    private let device = MetalBackdropSupport.device
    private let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?

    var isReady: Bool { pipeline != nil && queue != nil }

    private init() {
        queue = device?.makeCommandQueue()
        guard let device else {
            pipeline = nil
            return
        }

        do {
            let library = try device.makeLibrary(source: cardShaderSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "card_vertex")
            descriptor.fragmentFunction = library.makeFunction(name: "card_fragment")
            let attachment = descriptor.colorAttachments[0]
            attachment?.pixelFormat = .rgba16Float
            attachment?.isBlendingEnabled = true
            attachment?.rgbBlendOperation = .add
            attachment?.alphaBlendOperation = .add
            attachment?.sourceRGBBlendFactor = .sourceAlpha
            attachment?.sourceAlphaBlendFactor = .one
            attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            pipeline = nil
        }
    }

    func draw(in view: MTKView, uniforms: CardUniforms) {
        guard let pipeline,
              let queue,
              let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor)
        else { return }

        var values = uniforms
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&values, length: MemoryLayout<CardUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

struct MetalCardSurface: UIViewRepresentable {
    let fillTop: Color
    let fillBottom: Color
    let sheen: Double
    let specular: Double
    let shade: Double
    let shadeColor: Color
    var hdrEnabled: Bool = true

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MetalBackdropSupport.device)
        view.colorPixelFormat = .rgba16Float
        view.framebufferOnly = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.enableSetNeedsDisplay = true
        view.isPaused = true
        view.isUserInteractionEnabled = false
        view.layer.isOpaque = false
        view.autoResizeDrawable = false
        view.layer.magnificationFilter = .linear
        (view.layer as? CAMetalLayer)?.maximumDrawableCount = 2
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.update(view: view, config: self)
        view.setNeedsDisplay()
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.delegate = nil
        view.isPaused = true
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MTKViewDelegate {
        private static let renderScale: CGFloat = 0.5

        private var uniforms = CardUniforms()
        private var hdrEnabled = true

        func update(view: MTKView, config: MetalCardSurface) {
            var values = CardUniforms()
            values.fillTop = Self.rgba(config.fillTop)
            values.fillBottom = Self.rgba(config.fillBottom)
            values.sheen = SIMD4<Float>(1, 1, 1, Float(config.sheen))
            values.specular = SIMD4<Float>(1, 1, 1, Float(config.specular))
            let shade = Self.rgba(config.shadeColor)
            values.shade = SIMD4<Float>(shade.x, shade.y, shade.z, Float(config.shade))
            let size = view.bounds.size
            values.geometry = SIMD4<Float>(Float(size.width), Float(size.height), 0, 0)
            uniforms = values
            hdrEnabled = config.hdrEnabled
            applyDrawableSize(view)
        }

        func draw(in view: MTKView) {
            applyDrawableSize(view)
            var values = uniforms
            let edr = EDRSupport.configure(view, enabled: hdrEnabled)
            values.geometry.z = edr ? EDRSupport.glowStrength(for: view, scale: 0.8) : 0
            CardSurfaceRenderer.shared.draw(in: view, uniforms: values)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        private func applyDrawableSize(_ view: MTKView) {
            let bounds = view.bounds.size
            guard bounds.width > 1, bounds.height > 1 else { return }
            let target = CGSize(
                width: max(1, (bounds.width * Self.renderScale).rounded()),
                height: max(1, (bounds.height * Self.renderScale).rounded())
            )
            if view.drawableSize != target {
                view.drawableSize = target
            }
        }

        private static func rgba(_ color: Color) -> SIMD4<Float> {
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 1
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
            return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
        }
    }
}
