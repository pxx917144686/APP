import CoreGraphics
import QuartzCore
import SwiftUI
import UIKit

@MainActor
final class AsyncDisplayClock {
    static let shared = AsyncDisplayClock()

    private var link: CADisplayLink?
    private var targets = NSHashTable<AsyncDisplayView>.weakObjects()

    private init() {}

    func register(_ view: AsyncDisplayView) {
        targets.add(view)
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func unregister(_ view: AsyncDisplayView) {
        targets.remove(view)
        guard targets.allObjects.isEmpty else { return }
        link?.invalidate()
        link = nil
    }

    @objc private func step() {
        let views = targets.allObjects
        guard !views.isEmpty else {
            link?.invalidate()
            link = nil
            return
        }
        for view in views {
            view.commitPendingContents()
        }
    }
}

@MainActor
final class AsyncDisplayView: UIView {
    nonisolated static let renderQueue = DispatchQueue(
        label: "app.asyncdisplay.render",
        qos: .userInitiated,
        attributes: .concurrent
    )

    var renderer: ((CGContext, CGSize) -> Void)?

    private var renderedSize: CGSize = .zero
    private var renderedScale: CGFloat = 0
    private var generation = 0
    private var isRendering = false
    private var needsRender = false
    private var pendingImage: CGImage?
    private var pendingScale: CGFloat = 1
    private var pendingGeneration = -1
    private var resizeWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        layer.contentsGravity = .resize
        layer.magnificationFilter = .linear
        layer.minificationFilter = .linear
        layer.allowsGroupOpacity = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size.width >= 0.5, bounds.size.height >= 0.5 else { return }
        guard bounds.size != renderedSize || currentScale != renderedScale else { return }
        if layer.contents == nil {
            setNeedsAsyncDisplay()
        } else {
            scheduleCoalescedResize()
        }
    }

    private func scheduleCoalescedResize() {
        resizeWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.setNeedsAsyncDisplay()
        }
        resizeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: item)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            AsyncDisplayClock.shared.unregister(self)
        } else {
            setNeedsAsyncDisplay()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.displayScale != traitCollection.displayScale {
            setNeedsAsyncDisplay()
        }
    }

    private var currentScale: CGFloat {
        let scale = traitCollection.displayScale
        return scale > 0 ? scale : UIScreen.main.scale
    }

    func setNeedsAsyncDisplay() {
        guard renderer != nil, window != nil else { return }
        guard bounds.size.width >= 0.5, bounds.size.height >= 0.5 else { return }
        if isRendering {
            needsRender = true
            return
        }
        startRender()
    }

    private func startRender() {
        guard let renderer else { return }
        let size = bounds.size
        let scale = currentScale
        generation += 1
        let currentGeneration = generation
        renderedSize = size
        renderedScale = scale
        isRendering = true

        AsyncDisplayView.renderQueue.async { [weak self] in
            let canvas = IOSurfaceCanvas(size: size, scale: scale)
            var image: CGImage?
            if let canvas {
                canvas.withContext { context, pointSize in
                    renderer(context, pointSize)
                }
                image = canvas.makeImage()
            }
            let rendered = image

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if currentGeneration == self.generation, let rendered {
                        self.pendingImage = rendered
                        self.pendingScale = scale
                        self.pendingGeneration = currentGeneration
                        AsyncDisplayClock.shared.register(self)
                    } else {
                        self.renderedSize = .zero
                    }
                    self.isRendering = false
                    if self.needsRender {
                        self.needsRender = false
                        self.setNeedsAsyncDisplay()
                    }
                }
            }
        }
    }

    func commitPendingContents() {
        guard let image = pendingImage, pendingGeneration == generation else {
            pendingImage = nil
            AsyncDisplayClock.shared.unregister(self)
            return
        }
        pendingImage = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        layer.contentsScale = pendingScale
        CATransaction.commit()
        AsyncDisplayClock.shared.unregister(self)
    }

    func invalidateContent() {
        pendingImage = nil
        pendingGeneration = -1
        renderedSize = .zero
        setNeedsAsyncDisplay()
    }
}

@MainActor
struct AsyncDisplaySurface: UIViewRepresentable {
    var revision: Int
    var draw: (CGContext, CGSize) -> Void

    func makeUIView(context: Context) -> AsyncDisplayView {
        let view = AsyncDisplayView()
        view.renderer = draw
        return view
    }

    func updateUIView(_ uiView: AsyncDisplayView, context: Context) {
        uiView.renderer = draw
        if context.coordinator.revision != revision {
            context.coordinator.revision = revision
            uiView.invalidateContent()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var revision = Int.min
    }
}
