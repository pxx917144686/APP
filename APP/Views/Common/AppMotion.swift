import SwiftUI

enum AppMotion {

    static func emphasize(duration: Double = 0.45) -> Animation {
        .timingCurve(0.32, 0.72, 0, 1, duration: duration)
    }

    static let quick = Animation.easeInOut(duration: 0.15)

    static let standard = Animation.spring(response: 0.24, dampingFraction: 0.78)

    static let gentle = Animation.spring(response: 0.28, dampingFraction: 0.86)

    static let pill = Animation.spring(response: 0.42, dampingFraction: 0.86)

    static let internalShift = Animation.easeInOut(duration: 0.3)

    static func staggered(_ base: Animation = AppMotion.standard,
                          index: Int,
                          step: Double = 0.03,
                          maxSteps: Int = 12) -> Animation {
        let clamped = max(0, min(index, maxSteps))
        return base.delay(Double(clamped) * step)
    }

    static func rowTransition(index: Int,
                              scale: CGFloat = 0.96) -> AnyTransition {
        .asymmetric(
            insertion: .scale(scale: scale, anchor: .top)
                .combined(with: .opacity)
                .animation(AppMotion.staggered(index: index)),
            removal: .opacity.animation(.easeInOut(duration: 0.18))
        )
    }
}

extension View {
    /// 命名空间可选时的共享元素包装：nil 时原样返回。
    @ViewBuilder
    func morph(id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            self.matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}
