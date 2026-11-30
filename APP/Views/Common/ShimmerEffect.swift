import SwiftUI

struct ShimmerModifier: ViewModifier {
    var active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            if #available(iOS 17.0, *) {
                TimelineView(.animation) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    content
                        .colorEffect(ShaderLibrary.shimmerSweep(.float(time)))
                }
            } else {
                legacyShimmer(content)
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private func legacyShimmer(_ content: Content) -> some View {
        TimelineView(.animation) { timeline in
            let phase = CGFloat(timeline.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.3) / 1.3)
            content
                .overlay {
                    GeometryReader { proxy in
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0), location: 0),
                                .init(color: .white.opacity(0.32), location: 0.5),
                                .init(color: .white.opacity(0), location: 1)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: max(proxy.size.width * 0.55, 1))
                        .offset(x: (phase * 2.2 - 1) * proxy.size.width * 1.55)
                    }
                    .allowsHitTesting(false)
                }
                .mask(content)
        }
    }
}

extension View {
    func shimmering(active: Bool = true) -> some View {
        modifier(ShimmerModifier(active: active))
    }
}
