import SwiftUI
import UIKit

struct GlowBlob {
    var color: RGBAColor
    var centerOffset: CGPoint
    var radius: CGFloat
    var blurRadius: CGFloat

    fileprivate var extent: CGFloat {
        max(1, radius + blurRadius * 3)
    }

    fileprivate var gradient: Gradient {
        let sigma = max(1, blurRadius)
        let end = extent
        let sampleCount = 12
        var stops: [Gradient.Stop] = []
        stops.reserveCapacity(sampleCount + 1)
        for index in 0...sampleCount {
            let t = CGFloat(index) / CGFloat(sampleCount)
            let z = Double((end * t - radius) / (sigma * 1.414_213_562))
            let falloff = CGFloat(0.5 * erfc(z))
            let opacity = Double(color.alpha * max(0, min(1, falloff)))
            stops.append(
                Gradient.Stop(
                    color: Color(
                        .sRGB,
                        red: Double(color.red),
                        green: Double(color.green),
                        blue: Double(color.blue),
                        opacity: opacity
                    ),
                    location: t
                )
            )
        }
        return Gradient(stops: stops)
    }
}

struct GlowBackground: View {
    var baseTop: Color
    var baseBottom: Color
    var blobs: [GlowBlob]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [baseTop, baseBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            GeometryReader { proxy in
                let mid = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                ZStack {
                    ForEach(blobs.indices, id: \.self) { index in
                        let blob = blobs[index]
                        let extent = blob.extent
                        RadialGradient(
                            gradient: blob.gradient,
                            center: .center,
                            startRadius: 0,
                            endRadius: extent
                        )
                        .frame(width: extent * 2, height: extent * 2)
                        .position(x: mid.x + blob.centerOffset.x, y: mid.y + blob.centerOffset.y)
                    }
                }
            }
        }
        .clipped()
        .background(baseBottom)
    }
}

extension RGBAColor {
    func withAlpha(_ value: CGFloat) -> RGBAColor {
        RGBAColor(red: red, green: green, blue: blue, alpha: value)
    }
}
