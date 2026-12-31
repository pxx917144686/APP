import SwiftUI

private struct FastScrollingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isFastScrolling: Bool {
        get { self[FastScrollingKey.self] }
        set { self[FastScrollingKey.self] = newValue }
    }
}

struct ScrollOffsetReporter: ViewModifier {
    let tracker: ScrollVelocityTracker
    let space: String

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
        } else {
            content
                .background(
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: ScrollOffsetPreferenceKey.self,
                            value: geometry.frame(in: .named(space)).origin.y
                        )
                    }
                )
                .onPreferenceChange(ScrollOffsetPreferenceKey.self) { value in
                    tracker.update(offset: value)
                }
        }
    }
}

struct ScrollOffsetObserver: ViewModifier {
    let tracker: ScrollVelocityTracker
    // pt/s: a deliberate drag runs ~800-1500, a real flick >3000. Anything lower
    // (e.g. 320) trips on ordinary scrolling and flashes every glass surface.
    var threshold: CGFloat = 2500

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                abs(geometry.contentOffset.y)
            } action: { _, newValue in
                tracker.update(offset: newValue, threshold: threshold)
            }
        } else {
            content
        }
    }
}

struct FastScrollEnvironment: ViewModifier {
    var tracker: ScrollVelocityTracker

    func body(content: Content) -> some View {
        content.environment(\.isFastScrolling, tracker.isFast)
    }
}
