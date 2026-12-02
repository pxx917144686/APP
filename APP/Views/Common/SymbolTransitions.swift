import SwiftUI

private struct RepeatingPulseModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.symbolEffect(.pulse, options: .repeating, isActive: isActive)
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func symbolSwapTransition() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }

    func repeatingPulse(_ isActive: Bool) -> some View {
        modifier(RepeatingPulseModifier(isActive: isActive))
    }
}
