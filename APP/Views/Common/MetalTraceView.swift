import SwiftUI
import UIKit
import MetalKit

enum MetalBackdropSupport {
    static let device: MTLDevice? = MTLCreateSystemDefaultDevice()

    static var isAvailable: Bool { device != nil }
}

struct MetalTraceView: UIViewRepresentable {
    var points: [CGPoint]
    var baseline: CGFloat
    var lineColor: Color
    var fillColor: Color
    var lineWidth: CGFloat
    var glowWidth: CGFloat = 0
    var glowColor: Color = .clear
    var fillEnabled: Bool

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MetalBackdropSupport.device
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.enableSetNeedsDisplay = true
        view.isPaused = true
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        context.coordinator.configure(lineColor: lineColor, fillColor: fillColor)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.update(
            points: points,
            baseline: baseline,
            lineColor: lineColor,
            fillColor: fillColor,
            lineWidth: lineWidth,
            glowWidth: glowWidth,
            glowColor: glowColor,
            fillEnabled: fillEnabled
        )
        view.setNeedsDisplay()
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.delegate = nil
        view.isPaused = true
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private let commandQueue: MTLCommandQueue?
        private let pipeline: MTLRenderPipelineState?
        private var points: [CGPoint] = []
        private var baseline: CGFloat = 0
        private var lineWidth: CGFloat = 1.4
        private var glowWidth: CGFloat = 0
        private var fillEnabled = true
        private var lineColor = SIMD4<Float>(1, 1, 1, 1)
        private var fillColor = SIMD4<Float>(1, 1, 1, 0.2)
        private var glowColor = SIMD4<Float>(1, 1, 1, 0)
        private var lineVertices: [TraceVertex] = []
        private var glowVertices: [TraceVertex] = []
        private var fillVertices: [TraceVertex] = []

        override init() {
            commandQueue = MetalBackdropSupport.device?.makeCommandQueue()
            pipeline = Coordinator.makePipeline()
            super.init()
        }

        func configure(lineColor: Color, fillColor: Color) {
            self.lineColor = Coordinator.components(of: lineColor)
            self.fillColor = Coordinator.components(of: fillColor)
        }

        func update(points: [CGPoint],
                    baseline: CGFloat,
                    lineColor: Color,
                    fillColor: Color,
                    lineWidth: CGFloat,
                    glowWidth: CGFloat,
                    glowColor: Color,
                    fillEnabled: Bool) {
            self.points = points
            self.baseline = baseline
            self.lineColor = Coordinator.components(of: lineColor)
            self.fillColor = Coordinator.components(of: fillColor)
            self.glowColor = Coordinator.components(of: glowColor)
            self.lineWidth = lineWidth
            self.glowWidth = glowWidth
            self.fillEnabled = fillEnabled
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let pipeline,
                  let commandQueue,
                  let descriptor = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable else { return }

            let size = view.bounds.size
            guard size.width > 1, size.height > 1, points.count >= 2 else { return }

            buildVertices()

            guard let buffer = commandQueue.makeCommandBuffer(),
                  let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }

            encoder.setRenderPipelineState(pipeline)
            var viewport = SIMD2<Float>(Float(size.width), Float(size.height))
            encoder.setVertexBytes(&viewport, length: MemoryLayout<SIMD2<Float>>.size, index: 1)

            if fillEnabled, fillVertices.count >= 3 {
                encode(fillVertices, with: encoder)
            }
            if glowWidth > 0, glowVertices.count >= 3 {
                encode(glowVertices, with: encoder)
            }
            if lineVertices.count >= 3 {
                encode(lineVertices, with: encoder)
            }

            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }

        private func encode(_ vertices: [TraceVertex], with encoder: MTLRenderCommandEncoder) {
            let byteCount = vertices.count * MemoryLayout<TraceVertex>.stride
            guard let buffer = MetalBackdropSupport.device?.makeBuffer(bytes: vertices, length: byteCount, options: .storageModeShared) else {
                return
            }
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: vertices.count)
        }

        private func buildVertices() {
            lineVertices = ribbon(halfWidth: max(lineWidth, 0.5) * 0.5, color: lineColor)
            glowVertices = glowWidth > 0
                ? ribbon(halfWidth: glowWidth * 0.5, color: glowColor)
                : []

            guard fillEnabled else {
                fillVertices = []
                return
            }

            let baseY = Float(baseline)
            var fill: [TraceVertex] = []
            fill.reserveCapacity(points.count * 2)
            for point in points {
                let px = Float(point.x)
                fill.append(TraceVertex(position: SIMD2(px, Float(point.y)), color: fillColor))
                fill.append(TraceVertex(position: SIMD2(px, baseY),
                                        color: SIMD4<Float>(fillColor.x, fillColor.y, fillColor.z, 0)))
            }
            fillVertices = fill
        }

        private func ribbon(halfWidth: CGFloat, color: SIMD4<Float>) -> [TraceVertex] {
            guard points.count >= 2 else { return [] }
            let half = Float(halfWidth)
            var vertices: [TraceVertex] = []
            vertices.reserveCapacity(points.count * 2)

            for index in points.indices {
                let current = points[index]
                let previous = points[max(0, index - 1)]
                let next = points[min(points.count - 1, index + 1)]

                var dx = Float(next.x - previous.x)
                var dy = Float(next.y - previous.y)
                let length = sqrt(dx * dx + dy * dy)
                if length < 0.0001 {
                    dx = 1
                    dy = 0
                } else {
                    dx /= length
                    dy /= length
                }

                let px = Float(current.x)
                let py = Float(current.y)
                let offsetX = -dy * half
                let offsetY = dx * half

                vertices.append(TraceVertex(position: SIMD2(px + offsetX, py + offsetY), color: color))
                vertices.append(TraceVertex(position: SIMD2(px - offsetX, py - offsetY), color: color))
            }
            return vertices
        }

        private static func components(of color: Color) -> SIMD4<Float> {
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 1
            guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else {
                return SIMD4<Float>(1, 1, 1, 1)
            }
            return SIMD4(Float(r), Float(g), Float(b), Float(a))
        }

        private static func makePipeline() -> MTLRenderPipelineState? {
            guard let device = MetalBackdropSupport.device,
                  let library = try? device.makeLibrary(source: shaderSource, options: nil),
                  let vertexFunction = library.makeFunction(name: "trace_vertex"),
                  let fragmentFunction = library.makeFunction(name: "trace_fragment") else {
                return nil
            }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertexFunction
            descriptor.fragmentFunction = fragmentFunction
            let attachment = descriptor.colorAttachments[0]
            attachment?.pixelFormat = .bgra8Unorm
            attachment?.isBlendingEnabled = true
            attachment?.rgbBlendOperation = .add
            attachment?.alphaBlendOperation = .add
            attachment?.sourceRGBBlendFactor = .sourceAlpha
            attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment?.sourceAlphaBlendFactor = .one
            attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }

        private static let shaderSource = """
        #include <metal_stdlib>
        using namespace metal;

        struct VertexIn {
            float2 position;
            float4 color;
        };

        struct VertexOut {
            float4 position [[position]];
            float4 color;
        };

        vertex VertexOut trace_vertex(const device VertexIn *vertices [[buffer(0)]],
                                      uint vid [[vertex_id]],
                                      constant float2 &viewport [[buffer(1)]]) {
            VertexOut out;
            float2 p = vertices[vid].position;
            float2 ndc = float2(p.x / viewport.x * 2.0 - 1.0, 1.0 - p.y / viewport.y * 2.0);
            out.position = float4(ndc, 0.0, 1.0);
            out.color = vertices[vid].color;
            return out;
        }

        fragment float4 trace_fragment(VertexOut in [[stage_in]]) {
            return in.color;
        }
        """
    }
}

private struct TraceVertex {
    var position: SIMD2<Float>
    var color: SIMD4<Float>
}
