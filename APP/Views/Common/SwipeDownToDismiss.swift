import SwiftUI
import UIKit

private func traceScrollView(_ view: UIView, at point: CGPoint) -> UIScrollView? {
    for subview in view.subviews {
        let subviewPoint = view.convert(point, to: subview)
        if subview.frame.contains(point), let result = traceScrollView(subview, at: subviewPoint) {
            return result
        }
    }
    return view as? UIScrollView
}

private final class SwipeDownInternalDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        otherGestureRecognizer is UIPanGestureRecognizer
    }
}

final class SwipeDownToDismissRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onProgress: ((CGFloat, Bool) -> Void)?
    private let internalDelegate = SwipeDownInternalDelegate()
    private var beginPosition: CGPoint = .zero
    private var atTopOnBegin = false
    private(set) var pullDistance: CGFloat = 0

    private static let dismissThreshold: CGFloat = 110
    private static let maxPull: CGFloat = 260

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        delegate = internalDelegate
        delaysTouchesBegan = false
        cancelsTouchesInView = false
    }

    override func reset() {
        super.reset()
        state = .possible
        pullDistance = 0
        atTopOnBegin = false
    }

    private func scrollViewAtTop(_ point: CGPoint) -> Bool {
        guard let view else { return false }
        guard let scrollView = traceScrollView(view, at: point) else { return true }
        return scrollView.contentOffset.y <= scrollView.contentInset.top + 1
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard let touch = touches.first, let view else {
            state = .failed
            return
        }
        let point = touch.location(in: view)
        atTopOnBegin = scrollViewAtTop(point)
        if atTopOnBegin {
            beginPosition = point
        } else {
            state = .failed
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let touch = touches.first, let view else {
            state = .failed
            return
        }
        let point = touch.location(in: view)
        let translation = CGPoint(x: point.x - beginPosition.x, y: point.y - beginPosition.y)

        if state == .possible {
            if abs(translation.x) > 5 {
                state = .failed
                return
            }
            if atTopOnBegin && scrollViewAtTop(point) && translation.y > 2 {
                state = .began
                pullDistance = min(Self.maxPull, translation.y)
                onProgress?(pullDistance, false)
            } else if translation.y <= 0 || !atTopOnBegin {
                state = .failed
            }
        } else if state == .began || state == .changed {
            state = .changed
            pullDistance = min(Self.maxPull, max(0, translation.y))
            onProgress?(pullDistance, false)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        let shouldDismiss = state == .changed && pullDistance >= Self.dismissThreshold
        onProgress?(pullDistance, shouldDismiss)
        pullDistance = 0
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        onProgress?(0, false)
        pullDistance = 0
        state = .failed
    }
}

struct SwipeDownToDismissModifier: ViewModifier {
    let onDismiss: () -> Void

    func body(content: Content) -> some View {
        content.background {
            SwipeDownToDismissHost(onDismiss: onDismiss)
        }
    }
}

private struct SwipeDownToDismissHost: UIViewRepresentable {
    let onDismiss: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDismiss: onDismiss)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        context.coordinator.scheduleAttach(from: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onDismiss = onDismiss
    }

    final class Coordinator: NSObject {
        var onDismiss: () -> Void
        private weak var hostView: UIView?
        private weak var recognizer: SwipeDownToDismissRecognizer?

        init(onDismiss: @escaping () -> Void) {
            self.onDismiss = onDismiss
        }

        func scheduleAttach(from view: UIView) {
            hostView = view
            DispatchQueue.main.async { [weak self] in
                self?.tryAttach()
            }
        }

        private func tryAttach() {
            guard recognizer == nil, let host = hostView, let window = host.window else { return }
            guard let controller = Self.findPresentedController(in: window) else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    self?.tryAttach()
                }
                return
            }
            let recognizer = SwipeDownToDismissRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.onProgress = { [weak self] _, shouldDismiss in
                guard shouldDismiss else { return }
                DispatchQueue.main.async { [weak self] in
                    self?.onDismiss()
                }
            }
            controller.view.addGestureRecognizer(recognizer)
            self.recognizer = recognizer
        }

        @objc private func handle(_ recognizer: UIGestureRecognizer) {}

        private static func findPresentedController(in window: UIWindow) -> UIViewController? {
            var controller = window.rootViewController
            while let presented = controller?.presentedViewController {
                controller = presented
            }
            return controller
        }
    }
}

extension View {
    func swipeDownToDismiss(onDismiss: @escaping () -> Void) -> some View {
        modifier(SwipeDownToDismissModifier(onDismiss: onDismiss))
    }
}
