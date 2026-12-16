import SwiftUI

struct MotionTransition: Sendable {
    var duration: Double
    var delay: Double
    var spring: Spring?

    static let snappy = MotionTransition(duration: 0.12, delay: 0, spring: .init(response: 0.14, dampingFraction: 0.82))
    static let smooth = MotionTransition(duration: 0.18, delay: 0, spring: .init(response: 0.2, dampingFraction: 0.86))
    static let gentle = MotionTransition(duration: 0.24, delay: 0, spring: .init(response: 0.26, dampingFraction: 0.9))

    var animation: Animation {
        if let spring {
            return .spring(response: spring.response, dampingFraction: spring.dampingFraction).delay(delay)
        }
        return .easeInOut(duration: duration).delay(delay)
    }

    func run(_ body: () -> Void) {
        withAnimation(animation, body)
    }

    struct Spring: Sendable {
        var response: Double
        var dampingFraction: Double
    }
}
