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
    var mass: AppMotion.Mass = .small

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .scaleEffect(pressed && !reduceMotion ? scale : 1)
            .opacity(pressed ? 0.92 : 1)
            .animation(
                reduceMotion ? nil : (pressed ? mass.press : mass.release),
                value: pressed
            )
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed, haptic { Haptics.light() }
            }
    }
}
