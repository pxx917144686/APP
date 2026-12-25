import SwiftUI
import UIKit
import simd

private func helixComponents(_ color: Color) -> SIMD4<Float> {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 1
    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
    return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
}

struct DoubleHelixIndicator: View {
    var color: Color = .primary
    var dotSize: CGFloat = 2
    var spacing: CGFloat = 1
    var amplitude: CGFloat = 8
    var count: Int = 10
    var duration: Double = 2.3

    @State private var animating = false

    private var viewSize: CGSize {
        CGSize(
            width: CGFloat(count) * dotSize + CGFloat(max(0, count - 1)) * spacing,
            height: amplitude * 2 + dotSize
        )
    }

    var body: some View {
        if #available(iOS 17.0, *) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                let main = helixComponents(color)
                let dim = helixComponents(color.opacity(0.8))
                Rectangle()
                    .fill(Color.clear)
                    .colorEffect(
                        ShaderLibrary.helixDots(
                            .float2(Float(viewSize.width), Float(viewSize.height)),
                            .float(time),
                            .float(Float(count)),
                            .float(Float(amplitude)),
                            .float(Float(dotSize)),
                            .float4(main.x, main.y, main.z, main.w),
                            .float4(dim.x, dim.y, dim.z, dim.w)
                        )
                    )
            }
            .frame(width: viewSize.width, height: viewSize.height)
            .accessibilityLabel("loading".localized)
        } else {
            legacyBody
        }
    }

    @ViewBuilder
    private var legacyBody: some View {
        HStack(alignment: .center, spacing: spacing) {
            ForEach(0..<count, id: \.self) { index in
                ZStack {
                    Circle()
                        .fill(color.opacity(0.8))
                        .frame(width: dotSize, height: dotSize)
                        .offset(y: animating ? -amplitude : amplitude)

                    Circle()
                        .fill(color)
                        .frame(width: dotSize, height: dotSize)
                        .offset(y: animating ? amplitude : -amplitude)
                }
                .frame(height: amplitude * 2 + dotSize)
                .animation(
                    .easeInOut(duration: duration)
                        .repeatForever(autoreverses: true)
                        .delay(Double(index) * 0.1),
                    value: animating
                )
            }
        }
        .onAppear { animating = true }
        .accessibilityLabel("loading".localized)
    }
}
