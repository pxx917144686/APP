import Metal
import QuartzCore
import UIKit

final class IslandGenieOverlayView: UIView {
    enum Mode {
        case swallow
        case emerge
        case pulse
    }

    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let renderer: IslandGenieRenderer
    private let mode: Mode
    private let config: IslandGenieConfig
    private let baseFrame: IslandGenieCardFrame?
    private let islandRect: CGRect
    private let duration: TimeInterval
    private let initialProgress: CGFloat
    private let texture: MTLTexture?
    private let textureSize: CGSize
    private let tint: SIMD4<Float>
    private let showIsland: Bool
    private let completion: (() -> Void)?
    private let haptic = UIImpactFeedbackGenerator(style: .rigid)

    private var displayLink: CADisplayLink?
    private var startTimestamp: CFTimeInterval = 0
    private var finished = false
    private var didPlayHaptic = false

    private var metalLayer: CAMetalLayer? { layer as? CAMetalLayer }

    init(
        frame: CGRect,
        renderer: IslandGenieRenderer,
        mode: Mode,
        image: UIImage?,
        baseFrame: IslandGenieCardFrame?,
        islandRect: CGRect,
        tint: SIMD4<Float>,
        showIsland: Bool = true,
        duration: TimeInterval,
        initialProgress: CGFloat = 0,
        mipmapped: Bool = true,
        completion: (() -> Void)?
    ) {
        self.renderer = renderer
        self.mode = mode
        self.config = .standard
        self.baseFrame = baseFrame
        self.islandRect = islandRect
        self.tint = tint
        self.showIsland = showIsland
        self.duration = max(duration, 0.2)
        self.initialProgress = min(max(initialProgress, 0), 0.9)
        self.completion = completion

        let madeTexture = image.flatMap { renderer.makeTexture(image: $0, mipmapped: mipmapped) }
        self.texture = madeTexture
        if let madeTexture {
            self.textureSize = CGSize(width: madeTexture.width, height: madeTexture.height)
        } else {
            self.textureSize = .zero
        }

        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear

        guard let metalLayer else { return }
        metalLayer.device = renderer.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        metalLayer.presentsWithTransaction = false
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? UIScreen.main.scale
        contentScaleFactor = scale
        metalLayer?.contentsScale = scale
        metalLayer?.drawableSize = CGSize(
            width: max(bounds.width * scale, 1),
            height: max(bounds.height * scale, 1)
        )
    }

    func play() {
        guard !finished else { return }
        layoutIfNeeded()
        if initialProgress > 0.001 {
            render(raw: initialProgress, elapsed: 0)
        }
        haptic.prepare()
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func cancel() {
        guard !finished else { return }
        finish()
    }

    @objc private func step(_ link: CADisplayLink) {
        guard !finished else { return }
        if startTimestamp == 0 {
            startTimestamp = link.timestamp
        }

        let elapsed = max(link.timestamp - startTimestamp, 0)
        let linear = CGFloat(min(max(elapsed / duration, 0), 1))
        let raw = min(initialProgress + (1 - initialProgress) * linear, 1)
        render(raw: raw, elapsed: elapsed)
        if raw >= 1 {
            finish()
        }
    }

    private func render(raw: CGFloat, elapsed: CGFloat) {
        let eased = raw * raw * (3 - 2 * raw)
        let progress: CGFloat
        let presence: CGFloat
        let gulp: CGFloat

        switch mode {
        case .swallow:
            progress = eased
            presence = 1
            gulp = IslandGenieMath.smoothstep(0.55, 1, progress) * 0.5
        case .emerge:
            progress = 1 - (1 - pow(1 - raw, 2))
            presence = 1
            gulp = progress * 0.5
        case .pulse:
            progress = 0
            presence = CGFloat(sin(Double(raw) * .pi))
            gulp = presence * 0.8
        }

        if mode == .swallow, !didPlayHaptic, progress > 0.72 {
            didPlayHaptic = true
            haptic.impactOccurred(intensity: 0.7)
        } else if mode == .emerge, !didPlayHaptic, raw > 0.8 {
            didPlayHaptic = true
            haptic.impactOccurred(intensity: 0.5)
        }

        let fadeOut = mode == .emerge ? 1 : 1 - IslandGenieMath.smoothstep(0.92, 1, raw)
        let overlayAlpha = mode == .pulse ? presence * fadeOut : fadeOut
        let travel: CGFloat
        if let baseFrame {
            travel = max(baseFrame.center.y - islandRect.midY, 140)
        } else {
            travel = 1
        }
        let lift = -progress * travel

        var state = IslandGenieStateBuilder.state(
            config: config,
            base: baseFrame,
            lift: lift,
            drift: 0,
            travel: travel,
            island: islandRect,
            gulp: gulp,
            presence: presence,
            time: elapsed,
            viewSize: bounds.size,
            pixelScale: contentScaleFactor,
            textureSize: textureSize,
            overlayAlpha: overlayAlpha,
            tint: tint
        )

        if mode == .emerge {
            let settle = Float(1 - IslandGenieMath.smoothstep(0.9, 1, raw))
            state.uniforms.aura.x *= settle
            state.uniforms.shade.w *= settle
        }

        if !showIsland {
            state.uniforms.aura.x = 0
            state.uniforms.shade.w = 0
        }

        if let metalLayer {
            renderer.draw(uniforms: state.uniforms, texture: texture, region: state.region, layer: metalLayer)
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        displayLink?.invalidate()
        displayLink = nil
        removeFromSuperview()
        completion?()
    }
}
