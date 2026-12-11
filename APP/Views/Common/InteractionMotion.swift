import SwiftUI

private struct RevealOnAppearModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    var delay: Double
    var offset: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : offset)
            .animation(
                reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.84).delay(delay),
                value: appeared
            )
            .onAppear { appeared = true }
    }
}

extension View {
    func revealOnAppear(delay: Double = 0, offset: CGFloat = 8) -> some View {
        modifier(RevealOnAppearModifier(delay: delay, offset: offset))
    }
}
