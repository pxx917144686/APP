import SwiftUI
import UIKit

enum Haptics {
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    static var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: "hapticsEnabled") == nil { return true }
        return UserDefaults.standard.bool(forKey: "hapticsEnabled")
    }

    static func light() {
        guard isEnabled else { return }
        lightGenerator.prepare()
        lightGenerator.impactOccurred(intensity: 0.7)
    }

    static func soft() {
        guard isEnabled else { return }
        softGenerator.prepare()
        softGenerator.impactOccurred(intensity: 0.6)
    }

    static func medium() {
        guard isEnabled else { return }
        mediumGenerator.prepare()
        mediumGenerator.impactOccurred(intensity: 0.85)
    }

    static func selection() {
        guard isEnabled else { return }
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
    }

    static func success() {
        guard isEnabled else { return }
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.success)
    }

    static func warning() {
        guard isEnabled else { return }
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.warning)
    }

    static func error() {
        guard isEnabled else { return }
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.error)
    }
}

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
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.84).delay(delay * 0.4),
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
    static let standard: TimeInterval = 0

    @MainActor
    static func perform(
        after delay: TimeInterval = standard,
        action: @escaping @MainActor () -> Void
    ) {
        if delay <= 0 {
            action()
            return
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            action()
        }
    }
}

struct PressScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.95
    var haptic: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.11, dampingFraction: 0.78),
                value: configuration.isPressed
            )
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed, haptic { Haptics.light() }
            }
    }
}
