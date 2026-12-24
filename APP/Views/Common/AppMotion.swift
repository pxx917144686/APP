import SwiftUI

enum AppMotion {

    /// 体量分级：小控件轻快、大面板沉稳
    enum Mass {
        case small, medium, large

        /// 松开回弹：响应随体量变慢，阻尼保持轻微回弹不过度
        var release: Animation {
            switch self {
            case .small: return .spring(response: 0.24, dampingFraction: 0.62)
            case .medium: return .spring(response: 0.32, dampingFraction: 0.68)
            case .large: return .spring(response: 0.44, dampingFraction: 0.78)
            }
        }

        /// 按下蓄力：快而紧，不弹
        var press: Animation {
            switch self {
            case .small: return .easeOut(duration: 0.07)
            case .medium: return .easeOut(duration: 0.09)
            case .large: return .easeOut(duration: 0.11)
            }
        }
    }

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
