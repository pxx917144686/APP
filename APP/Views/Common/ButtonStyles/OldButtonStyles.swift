import SwiftUI

struct ScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(
                reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.72),
                value: configuration.isPressed
            )
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Haptics.light() }
            }
    }
}

struct PressableScaleModifier: ViewModifier {
    var isPressed: Bool
    var scale: CGFloat = 0.96

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed ? scale : 1.0)
            .animation(.spring(response: 0.13, dampingFraction: 0.7), value: isPressed)
    }
}

extension View {
    func pressableScale(_ isPressed: Bool, scale: CGFloat = 0.96) -> some View {
        modifier(PressableScaleModifier(isPressed: isPressed, scale: scale))
    }
}
