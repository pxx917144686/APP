import ActivityKit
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
        // List rows report transient zero/off-screen frames during swipe and
        // alert transitions. Keep the last usable frame so a later swallow
        // still has valid geometry instead of failing its visibility guard.
        guard frame.width > 4, frame.height > 4,
              frame.minX.isFinite, frame.minY.isFinite else { return }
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

    private static let activeOverlays = NSHashTable<IslandGenieOverlayView>.weakObjects()
    private static weak var cardFallbackView: UIImageView?
    private static var lastPulse = Date.distantPast
    private static var tintColor: UIColor = .white
    private static var accentTint: SIMD4<Float> {
        var red: CGFloat = 1
        var green: CGFloat = 1
        var blue: CGFloat = 1
        var alpha: CGFloat = 1
        tintColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return SIMD4<Float>(0, Float(red), Float(green), Float(blue))
    }

    static func updateTint(_ color: UIColor) {
        tintColor = color
    }

    static func warmUp() {
        DispatchQueue.global(qos: .utility).async {
            _ = IslandGenieRenderer.shared
        }
    }

    static func cancelAll() {
        for overlay in activeOverlays.allObjects {
            overlay.cancel()
        }
        cardFallbackView?.removeFromSuperview()
        cardFallbackView = nil
    }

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
        guard let window = keyWindow() else { return false }
        let visible = rect.intersection(window.bounds)
        guard visible.width > 4, visible.height > 4 else { return false }
        let island = IslandGenieGeometry.islandRect(in: window)
        guard !island.isEmpty else { return false }
        cancelAll()
        guard let image = snapshot(rect: visible, in: window) else { return false }
        let base = IslandGenieCardFrame(
            center: CGPoint(x: visible.midX, y: visible.midY),
            size: visible.size,
            cornerRadius: cornerRadius
        )
        guard let renderer = IslandGenieRenderer.shared else {
            startCardFallback(in: window, image: image, frame: visible, island: island)
            return false
        }
        let overlay = IslandGenieOverlayView(
            frame: window.bounds,
            renderer: renderer,
            mode: .swallow,
            image: image,
            baseFrame: base,
            islandRect: island,
            tint: accentTint,
            showIsland: !hasLiveActivity,
            duration: duration,
            completion: completion
        )
        activeOverlays.add(overlay)
        window.addSubview(overlay)
        overlay.play()
        return true
    }

    @discardableResult
    static func emerge(
        id: String,
        cornerRadius: CGFloat? = nil,
        duration: TimeInterval = 0.55,
        completion: (() -> Void)? = nil
    ) -> Bool {
        guard let entry = IslandGenieFrameStore.shared.entry(for: id) else { return false }
        return emerge(
            rect: entry.frame,
            cornerRadius: cornerRadius ?? entry.cornerRadius,
            duration: duration,
            completion: completion
        )
    }

    @discardableResult
    static func emerge(
        rect: CGRect,
        cornerRadius: CGFloat,
        duration: TimeInterval = 0.55,
        completion: (() -> Void)? = nil
    ) -> Bool {
        guard let window = keyWindow() else { return false }
        let visible = rect.intersection(window.bounds)
        guard visible.width > 4, visible.height > 4 else { return false }
        let island = IslandGenieGeometry.islandRect(in: window)
        guard !island.isEmpty else { return false }
        cancelAll()
        guard let image = snapshot(rect: visible, in: window) else { return false }
        let base = IslandGenieCardFrame(
            center: CGPoint(x: visible.midX, y: visible.midY),
            size: visible.size,
            cornerRadius: cornerRadius
        )
        guard let renderer = IslandGenieRenderer.shared else {
            startCardEmergeFallback(
                in: window,
                image: image,
                frame: visible,
                cornerRadius: cornerRadius,
                island: island,
                completion: completion
            )
            return true
        }
        let overlay = IslandGenieOverlayView(
            frame: window.bounds,
            renderer: renderer,
            mode: .emerge,
            image: image,
            baseFrame: base,
            islandRect: island,
            tint: accentTint,
            showIsland: !hasLiveActivity,
            duration: duration,
            completion: completion
        )
        activeOverlays.add(overlay)
        window.addSubview(overlay)
        overlay.play()
        return true
    }

    @discardableResult
    static func pulse(duration: TimeInterval = 0.75) -> Bool {
        guard !hasLiveActivity else { return false }
        guard let window = keyWindow(), let renderer = IslandGenieRenderer.shared else { return false }
        guard IslandGenieGeometry.hasPhysicalIsland(in: window) else { return false }
        guard activeOverlays.allObjects.isEmpty else { return false }
        guard Date().timeIntervalSince(lastPulse) > 1.4 else { return false }
        lastPulse = Date()
        let overlay = IslandGenieOverlayView(
            frame: window.bounds,
            renderer: renderer,
            mode: .pulse,
            image: nil,
            baseFrame: nil,
            islandRect: IslandGenieGeometry.islandRect(in: window),
            tint: accentTint,
            duration: duration,
            completion: nil
        )
        activeOverlays.add(overlay)
        window.addSubview(overlay)
        overlay.play()
        return true
    }

    private static func startCardFallback(in window: UIWindow, image: UIImage, frame: CGRect, island: CGRect) {
        let imageView = UIImageView(image: image)
        imageView.frame = frame
        imageView.contentMode = .scaleToFill
        imageView.isUserInteractionEnabled = false
        window.addSubview(imageView)
        cardFallbackView = imageView
        UIView.animate(
            withDuration: 0.35,
            delay: 0,
            options: [.curveEaseIn],
            animations: {
                imageView.frame = island
                imageView.alpha = 0
                imageView.layer.cornerRadius = island.height / 2
                imageView.clipsToBounds = true
            },
            completion: { _ in
                imageView.removeFromSuperview()
                if cardFallbackView === imageView {
                    cardFallbackView = nil
                }
            }
        )
    }

    private static func startCardEmergeFallback(
        in window: UIWindow,
        image: UIImage,
        frame: CGRect,
        cornerRadius: CGFloat,
        island: CGRect,
        completion: (() -> Void)?
    ) {
        let imageView = UIImageView(image: image)
        imageView.frame = island
        imageView.contentMode = .scaleToFill
        imageView.isUserInteractionEnabled = false
        imageView.alpha = 0.01
        imageView.layer.cornerRadius = island.height / 2
        imageView.clipsToBounds = true
        window.addSubview(imageView)
        cardFallbackView = imageView
        UIView.animate(
            withDuration: 0.5,
            delay: 0,
            usingSpringWithDamping: 0.82,
            initialSpringVelocity: 0.2,
            options: [.curveEaseOut],
            animations: {
                imageView.frame = frame
                imageView.alpha = 1
                imageView.layer.cornerRadius = cornerRadius
            },
            completion: { _ in
                imageView.removeFromSuperview()
                if cardFallbackView === imageView {
                    cardFallbackView = nil
                }
                completion?()
            }
        )
    }

    private static var hasLiveActivity: Bool {
        !Activity<IslandAttributes>.activities.isEmpty
            || !Activity<DecryptActivityAttributes>.activities.isEmpty
            || !Activity<InstallActivityAttributes>.activities.isEmpty
    }

    private static func keyWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first { $0.isKeyWindow }
            ?? windows.first { !$0.isHidden && $0.windowLevel == .normal }
            ?? windows.first
    }

    private static func snapshot(
        rect: CGRect,
        in window: UIWindow,
        preferDrawHierarchy: Bool = true,
        scale: CGFloat? = nil
    ) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale ?? window.screen.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: rect.size, format: format)
        return renderer.image { context in
            context.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
            if preferDrawHierarchy {
                if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) {
                    window.layer.render(in: context.cgContext)
                }
            } else {
                window.layer.render(in: context.cgContext)
            }
        }
    }
}
