import SwiftUI
import UIKit

struct IslandGenieFrameEntry {
    let frame: CGRect
    let cornerRadius: CGFloat
}

final class IslandGenieFrameStore {
    static let shared = IslandGenieFrameStore()

    private var entries: [String: IslandGenieFrameEntry] = [:]

    private init() {}

    func set(_ frame: CGRect, cornerRadius: CGFloat, for id: String) {
        entries[id] = IslandGenieFrameEntry(frame: frame, cornerRadius: cornerRadius)
    }

    func entry(for id: String) -> IslandGenieFrameEntry? {
        entries[id]
    }

    func remove(_ id: String) {
        entries.removeValue(forKey: id)
    }
}

private struct IslandGenieAnchorModifier: ViewModifier {
    let id: String
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            IslandGenieFrameStore.shared.set(
                                proxy.frame(in: .global),
                                cornerRadius: cornerRadius,
                                for: id
                            )
                        }
                        .onChange(of: proxy.frame(in: .global)) { frame in
                            IslandGenieFrameStore.shared.set(
                                frame,
                                cornerRadius: cornerRadius,
                                for: id
                            )
                        }
                }
            )
            .onDisappear {
                IslandGenieFrameStore.shared.remove(id)
            }
    }
}

extension View {
    func islandGenieAnchor(_ id: String, cornerRadius: CGFloat = 16) -> some View {
        modifier(IslandGenieAnchorModifier(id: id, cornerRadius: cornerRadius))
    }
}

enum IslandGenie {
    static var isAvailable: Bool {
        IslandGenieRenderer.shared != nil
    }

    private static var lastPulse = Date.distantPast

    @discardableResult
    static func swallow(
        id: String,
        cornerRadius: CGFloat? = nil,
        duration: TimeInterval = 0.9,
        completion: (() -> Void)? = nil
    ) -> Bool {
        guard let entry = IslandGenieFrameStore.shared.entry(for: id) else { return false }
        return swallow(
            rect: entry.frame,
            cornerRadius: cornerRadius ?? entry.cornerRadius,
            duration: duration,
            completion: completion
        )
    }

    @discardableResult
    static func swallow(
        rect: CGRect,
        cornerRadius: CGFloat,
        duration: TimeInterval = 0.9,
        completion: (() -> Void)? = nil
    ) -> Bool {
        guard let window = keyWindow(), let renderer = IslandGenieRenderer.shared else { return false }
        let visible = rect.intersection(window.bounds)
        guard visible.width > 4, visible.height > 4 else { return false }
        let island = IslandGenieGeometry.islandRect(in: window)
        guard !island.isEmpty else { return false }
        guard let image = snapshot(rect: visible, in: window) else { return false }
        let base = IslandGenieCardFrame(
            center: CGPoint(x: visible.midX, y: visible.midY),
            size: visible.size,
            cornerRadius: cornerRadius
        )
        let overlay = IslandGenieOverlayView(
            frame: window.bounds,
            renderer: renderer,
            mode: .swallow,
            image: image,
            baseFrame: base,
            islandRect: island,
            duration: duration,
            completion: completion
        )
        window.addSubview(overlay)
        overlay.play()
        return true
    }

    @discardableResult
    static func pulse(duration: TimeInterval = 0.75) -> Bool {
        guard let window = keyWindow(), let renderer = IslandGenieRenderer.shared else { return false }
        guard IslandGenieGeometry.hasPhysicalIsland(in: window) else { return false }
        guard Date().timeIntervalSince(lastPulse) > 1.4 else { return false }
        lastPulse = Date()
        let overlay = IslandGenieOverlayView(
            frame: window.bounds,
            renderer: renderer,
            mode: .pulse,
            image: nil,
            baseFrame: nil,
            islandRect: IslandGenieGeometry.islandRect(in: window),
            duration: duration,
            completion: nil
        )
        window.addSubview(overlay)
        overlay.play()
        return true
    }

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    private static func snapshot(rect: CGRect, in window: UIWindow) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: rect.size, format: format)
        return renderer.image { context in
            context.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) {
                window.layer.render(in: context.cgContext)
            }
        }
    }
}
