import SwiftUI

final class SweepAnchorStore {
    static let shared = SweepAnchorStore()
    private var frames: [String: CGRect] = [:]

    private init() {}

    func set(_ frame: CGRect, for id: String) {
        guard frame.width > 4, frame.height > 4,
              frame.minX.isFinite, frame.minY.isFinite else { return }
        frames[id] = frame
    }

    func center(for id: String) -> CGPoint? {
        guard let frame = frames[id] else { return nil }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func remove(_ id: String) {
        frames.removeValue(forKey: id)
    }
}

struct SweepAnchorModifier: ViewModifier {
    let id: String

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            SweepAnchorStore.shared.set(proxy.frame(in: .global), for: id)
                        }
                        .glassOnChange(of: proxy.frame(in: .global)) { frame in
                            SweepAnchorStore.shared.set(frame, for: id)
                        }
                }
            )
            .onDisappear {
                SweepAnchorStore.shared.remove(id)
            }
    }
}

extension View {
    func sweepAnchor(_ id: String) -> some View {
        modifier(SweepAnchorModifier(id: id))
    }
}
