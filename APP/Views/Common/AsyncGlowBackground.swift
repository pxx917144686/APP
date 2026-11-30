import CoreGraphics
import SwiftUI
import UIKit

struct GlowBlob {
    var color: RGBAColor
    var centerOffset: CGPoint
    var radius: CGFloat
    var blurRadius: CGFloat
}

struct AsyncGlowBackground: View {
    var baseTop: Color
    var baseBottom: Color
    var blobs: [GlowBlob]

    private var signature: Int {
        var hasher = Hasher()
        hasher.combine(baseTop.description)
        hasher.combine(baseBottom.description)
        for blob in blobs {
            hasher.combine(blob.color.red)
            hasher.combine(blob.color.green)
            hasher.combine(blob.color.blue)
            hasher.combine(blob.color.alpha)
            hasher.combine(blob.centerOffset.x)
            hasher.combine(blob.centerOffset.y)
            hasher.combine(blob.radius)
            hasher.combine(blob.blurRadius)
        }
        return hasher.finalize()
    }

    var body: some View {
        let top = RGBAColor(UIColor(baseTop))
        let bottom = RGBAColor(UIColor(baseBottom))
        let snapshot = blobs
        AsyncDisplaySurface(revision: signature) { context, size in
            GlowPainter.draw(context: context, size: size, baseTop: top, baseBottom: bottom, blobs: snapshot)
        }
        .background(baseBottom)
    }
}

enum GlowPainter {
    static func draw(
        context: CGContext,
        size: CGSize,
        baseTop: RGBAColor,
        baseBottom: RGBAColor,
        blobs: [GlowBlob]
    ) {
        guard size.width > 0, size.height > 0 else { return }
        let rect = CGRect(origin: .zero, size: size)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        context.saveGState()
        context.clip(to: rect)

        if let gradient = CGGradient(
            colorsSpace: space,
            colors: [baseTop.cgColor(), baseBottom.cgColor()] as CFArray,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.maxX, y: rect.maxY),
                options: []
            )
        }

        context.setBlendMode(.normal)
        for blob in blobs {
            drawBlob(blob, in: rect, context: context, space: space)
        }

        context.restoreGState()
    }

    private static func drawBlob(_ blob: GlowBlob, in rect: CGRect, context: CGContext, space: CGColorSpace) {
        let center = CGPoint(
            x: rect.midX + blob.centerOffset.x,
            y: rect.midY + blob.centerOffset.y
        )
        let sigma = max(1, blob.blurRadius)
        let end = blob.radius + sigma * 3
        guard end > 0 else { return }

        let sampleCount = 12
        var colors: [CGColor] = []
        var locations: [CGFloat] = []
        for index in 0...sampleCount {
            let t = CGFloat(index) / CGFloat(sampleCount)
            let radius = end * t
            let z = Double((radius - blob.radius) / (sigma * 1.414_213_562))
            let alpha = CGFloat(0.5 * erfc(z))
            locations.append(t)
            colors.append(blob.color.cgColor(alpha: alpha))
        }

        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations) else { return }
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: end,
            options: [.drawsAfterEndLocation]
        )
    }
}

extension RGBAColor {
    func withAlpha(_ value: CGFloat) -> RGBAColor {
        RGBAColor(red: red, green: green, blue: blue, alpha: value)
    }
}
