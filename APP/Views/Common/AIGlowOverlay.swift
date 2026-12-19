import SwiftUI
import UIKit

@MainActor
final class AIGlowCenter: ObservableObject {
    static let shared = AIGlowCenter()

    @Published fileprivate(set) var progress: CGFloat = 0
    @Published fileprivate(set) var tint: Color = .white
    private var running = false

    func trigger(tint: Color) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        guard !running else { return }
        running = true
        self.tint = tint
        progress = 0
        withAnimation(.easeInOut(duration: 0.9)) {
            progress = 1
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            progress = 0
            running = false
        }
    }
}

struct ThemeGlowPulseView: View {
    let progress: CGFloat
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let maxDim = hypot(proxy.size.width, proxy.size.height)
            // 柔和的单次光晕呼吸：中心径向柔光缓入缓出，无环形硬边
            RadialGradient(
                stops: [
                    .init(color: Color.white.opacity(0.12), location: 0),
                    .init(color: tint.opacity(0.14), location: 0.4),
                    .init(color: tint.opacity(0), location: 1)
                ],
                center: .center,
                startRadius: 0,
                endRadius: maxDim * 0.72
            )
            .scaleEffect(0.78 + sin(progress * .pi) * 0.22)
            .opacity(Double(sin(progress * .pi)))
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct AIGlowHost: ViewModifier {
    @ObservedObject private var center = AIGlowCenter.shared

    func body(content: Content) -> some View {
        content.overlay {
            if center.progress > 0 {
                ThemeGlowPulseView(progress: center.progress, tint: center.tint)
            }
        }
    }
}

extension View {
    func aiGlowHost() -> some View {
        modifier(AIGlowHost())
    }
}
