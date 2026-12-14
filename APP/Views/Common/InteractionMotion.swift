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

enum InteractionTiming {
    static let standard: TimeInterval = 0.1

    @MainActor
    static func perform(
        after delay: TimeInterval = standard,
        action: @escaping @MainActor () -> Void
    ) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            action()
        }
    }
}

struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
