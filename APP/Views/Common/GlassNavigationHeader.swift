import SwiftUI
import UIKit

struct GlassHeaderButton: View {
    var systemName: String
    var tint: Color? = nil
    var accessibilityLabel: String? = nil
    var action: () -> Void

    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        Button(action: action) {
            ZStack {
                Color.clear
                    .liquidGlassCircle(live: true, interactive: true, showsRim: !themeManager.isDarkMode)

                Image(systemName: systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint ?? themeManager.textPrimary)
            }
            .frame(width: 36, height: 36)
            .contentShape(Circle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(accessibilityLabel ?? "")
    }
}

struct GlassNavigationHeader<Trailing: View>: View {
    var title: String
    var leadingIcon: String
    var onLeading: (() -> Void)?
    var trailing: Trailing
    var hidesWhenEmpty: Bool = false

    @Environment(ThemeManager.self) private var themeManager

    init(
        title: String,
        leadingIcon: String = "chevron.left",
        onLeading: (() -> Void)? = nil,
        hidesWhenEmpty: Bool = false,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.leadingIcon = leadingIcon
        self.onLeading = onLeading
        self.trailing = trailing()
        self.hidesWhenEmpty = hidesWhenEmpty
    }

    var body: some View {
        Group {
            if hidesWhenEmpty && title.isEmpty && onLeading == nil {
                EmptyView()
            } else {
                ZStack {
                    if !title.isEmpty {
                        Text(title)
                            .font(.app(size: 17, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 56)
                            .accessibilityAddTraits(.isHeader)
                    }

                    HStack(spacing: 10) {
                        if let onLeading {
                            GlassHeaderButton(systemName: leadingIcon, action: onLeading)
                        }

                        Spacer(minLength: 0)

                        trailing
                    }
                }
                .frame(height: 44)
                .padding(.horizontal, 16)
            }
        }
    }
}

extension GlassNavigationHeader where Trailing == EmptyView {
    init(title: String, leadingIcon: String = "chevron.left", onLeading: (() -> Void)? = nil) {
        self.init(title: title, leadingIcon: leadingIcon, onLeading: onLeading, hidesWhenEmpty: true, trailing: { EmptyView() })
    }
}

private struct GlassTopBackgroundModifier: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isFastScrolling) private var isFastScrolling

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { proxy in
                if reduceTransparency {
                    themeManager.surfacePrimary
                        .frame(width: proxy.size.width, height: proxy.size.height + 64)
                        .offset(y: -64)
                } else if !themeManager.liquidGlassEnabled || isFastScrolling {
                    // Fast scrolling drops only the expensive blur view; the sheen and
                    // tint stay so the header doesn't visibly vanish and pop back.
                    ZStack {
                        if let tint = themeManager.presetCardTint {
                            tint
                        }

                        LinearGradient(
                            colors: [
                                Color.white.opacity((colorScheme == .dark ? 0.10 : 0.22) * themeManager.glassIntensity),
                                Color.white.opacity((colorScheme == .dark ? 0.035 : 0.08) * themeManager.glassIntensity),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height + 64)
                    .offset(y: -64)
                    .allowsHitTesting(false)
                } else {
                    ZStack {
                        GlassTopBlurViewRepresentable(style: themeManager.glassBlurStyle)

                        if let tint = themeManager.presetCardTint {
                            tint
                        }

                        LinearGradient(
                            colors: [
                                Color.white.opacity((colorScheme == .dark ? 0.10 : 0.22) * themeManager.glassIntensity),
                                Color.white.opacity((colorScheme == .dark ? 0.035 : 0.08) * themeManager.glassIntensity),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height + 64)
                    .offset(y: -64)
                    .allowsHitTesting(false)
                }
            }
        }
    }
}

private struct GlassTopBlurViewRepresentable: UIViewRepresentable {
    let style: UIBlurEffect.Style

    func makeUIView(context: Context) -> GlassTopBlurUIView {
        GlassTopBlurUIView(style: style)
    }

    func updateUIView(_ uiView: GlassTopBlurUIView, context: Context) {
        uiView.updateBlurStyle(style)
    }
}

private final class GlassTopBlurUIView: UIView {
    private static var effectCache: [UIBlurEffect.Style: UIBlurEffect] = [:]
    private static let effectLock = NSLock()

    private static func effect(for style: UIBlurEffect.Style) -> UIBlurEffect {
        effectLock.lock()
        defer { effectLock.unlock() }
        if let cached = effectCache[style] { return cached }
        let made = UIBlurEffect(style: style)
        effectCache[style] = made
        return made
    }

    private var backdropLayer: CALayer?
    private var maskSourceLayer: CALayer?
    private let effectView: UIVisualEffectView
    private let gradientMask = CAGradientLayer()
    private var currentBlurStyle: UIBlurEffect.Style

    init(style: UIBlurEffect.Style) {
        currentBlurStyle = style
        effectView = UIVisualEffectView(effect: Self.effect(for: style))
        super.init(frame: .zero)

        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.allowsGroupOpacity = false

        effectView.isUserInteractionEnabled = false
        effectView.contentView.alpha = 0
        effectView.layer.mask = gradientMask

        gradientMask.colors = [
            UIColor.white.cgColor,
            UIColor.white.withAlphaComponent(0.42).cgColor,
            UIColor.clear.cgColor
        ]
        gradientMask.locations = [0.0, 0.55, 1.0]
        gradientMask.startPoint = CGPoint(x: 0.5, y: 0.0)
        gradientMask.endPoint = CGPoint(x: 0.5, y: 1.0)

        addSubview(effectView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateBlurStyle(_ style: UIBlurEffect.Style) {
        guard currentBlurStyle != style else { return }
        currentBlurStyle = style
        effectView.effect = Self.effect(for: style)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        backdropLayer?.frame = bounds
        maskSourceLayer?.frame = bounds
        effectView.frame = bounds
        gradientMask.frame = bounds
    }

    private static func makeMaskImage() -> CGImage? {
        let size = CGSize(width: 1.0, height: 256.0)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [
                UIColor.white.cgColor,
                UIColor.white.withAlphaComponent(0.35).cgColor,
                UIColor.clear.cgColor
            ] as CFArray
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0.0, 0.55, 1.0]
            ) else {
                return
            }
            context.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0.0, y: 0.0),
                end: CGPoint(x: 0.0, y: size.height),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }.cgImage
    }

    private static func makeBackdropLayer() -> CALayer? {
        let name = ("CA" as NSString).appendingFormat("BackdropLayer")
        guard let cls = NSClassFromString(name as String) as AnyObject as? NSObject else {
            return nil
        }
        guard let allocMethod = cls.method(for: NSSelectorFromString("alloc")) else {
            return nil
        }
        typealias AllocFunction = @convention(c) (AnyObject, Selector) -> NSObject?
        let allocFunction = unsafeBitCast(allocMethod, to: AllocFunction.self)
        guard let instance = allocFunction(cls, NSSelectorFromString("alloc")) else {
            return nil
        }
        guard let initMethod = instance.method(for: NSSelectorFromString("init")) else {
            return nil
        }
        typealias InitFunction = @convention(c) (NSObject, Selector) -> NSObject?
        let initFunction = unsafeBitCast(initMethod, to: InitFunction.self)
        return initFunction(instance, NSSelectorFromString("init")) as? CALayer
    }

    private static func makeVariableBlurFilter(radius: CGFloat) -> NSObject? {
        let selector = NSSelectorFromString("filterWithType:")
        guard let cls = NSClassFromString("CAFilter"),
              let meta = object_getClass(cls),
              class_respondsToSelector(meta, selector) else {
            return nil
        }
        typealias FilterWithType = @convention(c) (AnyObject, Selector, NSString) -> Unmanaged<AnyObject>?
        let implementation = class_getMethodImplementation(meta, selector)
        let function = unsafeBitCast(implementation, to: FilterWithType.self)
        guard let filter = function(cls, selector, "variableBlur" as NSString)?.takeUnretainedValue() as? NSObject else {
            return nil
        }
        filter.setValue(radius, forKey: "inputRadius")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        return filter
    }
}

extension View {
    func glassTopBackground() -> some View {
        modifier(GlassTopBackgroundModifier())
    }
}

struct HideTopScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}
