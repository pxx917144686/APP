import SwiftUI

struct ViscousSearchControl<Field: View>: View {
    let showsClear: Bool
    let height: CGFloat
    let gap: CGFloat
    let onClear: () -> Void
    let field: () -> Field

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var merged: CGFloat = 0
    @State private var dragOffset: CGSize = .zero
    @State private var showsDroplet = false

    init(
        showsClear: Bool,
        height: CGFloat = 50,
        gap: CGFloat = 12,
        onClear: @escaping () -> Void,
        @ViewBuilder field: @escaping () -> Field
    ) {
        self.showsClear = showsClear
        self.height = height
        self.gap = gap
        self.onClear = onClear
        self.field = field
    }

    private var mergesNatively: Bool {
        if #available(iOS 26.0, *) {
            return themeManager.liquidGlassEnabled
                && themeManager.glassStyle?.usesSystemGlass != false
                && !reduceTransparency
        }
        return false
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let circleSize = height
            let idlePillWidth = max(0, width - gap - circleSize)
            let progress = min(max(merged, 0), 1)
            let native = mergesNatively

            ZStack(alignment: .topLeading) {
                fieldPill(width: width, native: native)

                if !native {
                    ViscousDropletBridge(
                        progress: merged,
                        idlePillWidth: idlePillWidth,
                        mergedPillWidth: width,
                        dropletSize: circleSize,
                        dropletGap: gap,
                        mergedSlot: 0,
                        height: height,
                        tint: themeManager.accentColor.opacity(0.92),
                        pullOffset: dragOffset
                    )
                    .frame(width: width, height: height, alignment: .topLeading)
                }

                if showsDroplet {
                    clearButton(size: circleSize, native: native)
                        .frame(width: width, height: height, alignment: .trailing)
                        .offset(x: dragOffset.width, y: dragOffset.height)
                        .modifier(ClearRevealMask(enabled: !native, merged: merged, width: width, height: height, gap: gap))
                        .allowsHitTesting(progress < 0.999)
                        .accessibilityHidden(progress >= 0.999)
                        .transition(.identity)
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .modifier(NativeGlassMerge(enabled: native, spacing: gap - 2))
        }
        .frame(height: height)
        .onAppear {
            merged = showsClear ? 0 : 1
            showsDroplet = showsClear
            dragOffset = .zero
        }
        .onChange(of: showsClear) { _, isShowingClear in
            if reduceMotion {
                merged = isShowingClear ? 0 : 1
                showsDroplet = isShowingClear
                dragOffset = .zero
            } else if isShowingClear {
                showsDroplet = true
                withAnimation(Animation.spring(response: 0.55, dampingFraction: 0.82)) {
                    merged = 0
                    dragOffset = .zero
                }
            } else {
                withAnimation(Animation.spring(response: 0.55, dampingFraction: 0.82)) {
                    merged = 1
                    dragOffset = .zero
                } completion: {
                    if merged >= 0.999 {
                        showsDroplet = false
                    }
                }
            }
        }
    }

    private func fieldPill(width: CGFloat, native: Bool) -> some View {
        HStack(spacing: 8) {
            field()
        }
        .padding(.horizontal, 18)
        .modifier(SplitPillWidth(merged: merged, width: width, height: height, gap: gap))
        .clipShape(Capsule(style: .continuous))
        .contentShape(Capsule(style: .continuous))
        .modifier(
            SearchGlassSurface(
                cornerRadius: height / 2,
                interactive: false,
                showsRim: !themeManager.isDarkMode,
                attached: native
            )
        )
    }

    private func clearButton(size: CGFloat, native: Bool) -> some View {
        Button(action: onClear) {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.38, weight: .medium))
                .foregroundColor(themeManager.textPrimary)
                .modifier(ClearGlyphFade(merged: merged))
                .frame(width: size, height: size)
                .contentShape(Circle())
                .modifier(
                    SearchGlassSurface(
                        cornerRadius: size / 2,
                        interactive: true,
                        showsRim: !themeManager.isDarkMode,
                        attached: native
                    )
                )
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.9))
        .highPriorityGesture(stretchGesture)
        .accessibilityLabel("clear".localized)
    }

    private var stretchGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard !reduceMotion else { return }
                let offset = pulledOffset(for: value.translation)
                withAnimation(GlassActionStyle.stretchFollow) {
                    dragOffset = offset
                }
            }
            .onEnded { _ in
                if reduceMotion {
                    dragOffset = .zero
                } else {
                    withAnimation(GlassActionStyle.stretchReturn) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func pulledOffset(for translation: CGSize) -> CGSize {
        let distance = hypot(translation.width, translation.height)
        guard distance > 0 else { return .zero }
        let reach = max(0, distance - GlassActionStyle.grabDeadZone)
        let pull = min(reach * GlassActionStyle.grabGain, GlassActionStyle.grabMax)
        let ux = translation.width / distance
        let uy = translation.height / distance
        return CGSize(
            width: min(max(0, ux * pull), GlassActionStyle.grabMaxHorizontal),
            height: uy * pull
        )
    }

}

private struct SplitPillWidth: ViewModifier {
    var merged: CGFloat
    let width: CGFloat
    let height: CGFloat
    let gap: CGFloat

    var animatableData: CGFloat {
        get { merged }
        set { merged = newValue }
    }

    func body(content: Content) -> some View {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return withTransaction(transaction) {
            content.frame(width: viscousPillWidth(merged, width, height, gap), height: height, alignment: .leading)
        }
    }
}

private struct ClearGlyphFade: ViewModifier {
    var merged: CGFloat

    var animatableData: CGFloat {
        get { merged }
        set { merged = newValue }
    }

    func body(content: Content) -> some View {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return withTransaction(transaction) {
            content.opacity(Double(1 - viscousSmoothstep(0.16, 0.40, merged)))
        }
    }
}

private struct SearchGlassSurface: ViewModifier {
    @Environment(ThemeManager.self) private var themeManager

    let cornerRadius: CGFloat
    let interactive: Bool
    let showsRim: Bool
    let attached: Bool

    func body(content: Content) -> some View {
        if !themeManager.liquidGlassEnabled {
            content.background {
                Capsule(style: .continuous)
                    .fill(themeManager.surfacePrimary.opacity(0.32))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(themeManager.hairline(0.14), lineWidth: 0.6)
                    )
            }
        } else if attached {
            content.liquidGlassSurface(
                cornerRadius: cornerRadius,
                live: true,
                interactive: interactive,
                showsRim: showsRim
            )
        } else {
            content.background {
                Color.clear
                    .liquidGlassSurface(
                        cornerRadius: cornerRadius,
                        live: true,
                        interactive: interactive,
                        showsRim: showsRim
                    )
            }
        }
    }
}

private struct NativeGlassMerge: ViewModifier {
    let enabled: Bool
    let spacing: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), enabled {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

private struct ClearRevealMask: ViewModifier {
    let enabled: Bool
    var merged: CGFloat
    let width: CGFloat
    let height: CGFloat
    let gap: CGFloat

    var animatableData: CGFloat {
        get { merged }
        set { merged = newValue }
    }

    func body(content: Content) -> some View {
        if enabled {
            content.mask {
                OutsidePillShape(
                    pillWidth: viscousPillWidth(merged, width, height, gap),
                    height: height
                )
            }
        } else {
            content
        }
    }
}

private struct OutsidePillShape: Shape {
    let pillWidth: CGFloat
    let height: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(rect).subtracting(
            Capsule(style: .continuous).path(in: CGRect(x: 0, y: 0, width: pillWidth, height: height))
        )
    }
}

private func viscousPillWidth(_ merged: CGFloat, _ width: CGFloat, _ height: CGFloat, _ gap: CGFloat) -> CGFloat {
    let idle = max(0, width - gap - height)
    return idle + (width - idle) * min(max(merged, 0), 1)
}

private func viscousSmoothstep(_ lower: CGFloat, _ upper: CGFloat, _ value: CGFloat) -> CGFloat {
    let t = min(max((value - lower) / (upper - lower), 0), 1)
    return t * t * (3 - 2 * t)
}
