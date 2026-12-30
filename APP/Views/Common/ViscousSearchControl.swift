import SwiftUI

struct ViscousSearchControl<Field: View>: View {
    let showsClear: Bool
    let height: CGFloat
    let gap: CGFloat
    let onClear: () -> Void
    let field: () -> Field

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var merged: CGFloat = 0
    @State private var dragOffset: CGSize = .zero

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

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let circleSize = height
            let idlePillWidth = max(0, width - gap - circleSize)
            let progress = min(max(merged, 0), 1)
            let pillWidth = lerp(idlePillWidth, width, progress)
            let dropletX = lerp(idlePillWidth + gap, width - circleSize, progress)

            ZStack(alignment: .topLeading) {
                HStack(spacing: 8) {
                    field()
                }
                .padding(.horizontal, 18)
                .frame(width: pillWidth, height: height, alignment: .leading)
                .background {
                    if themeManager.liquidGlassEnabled {
                        Color.clear
                            .liquidGlassSurface(
                                cornerRadius: height / 2,
                                live: true,
                                interactive: false,
                                showsRim: !themeManager.isDarkMode
                            )
                    } else {
                        Capsule(style: .continuous)
                            .fill(themeManager.surfacePrimary.opacity(0.32))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(themeManager.hairline(0.14), lineWidth: 0.6)
                            )
                    }
                }
                .clipShape(Capsule(style: .continuous))
                .contentShape(Capsule(style: .continuous))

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

                clearButton(size: circleSize, progress: progress)
                    .offset(x: dropletX + dragOffset.width, y: dragOffset.height)
                    .allowsHitTesting(progress < 0.999)
                    .accessibilityHidden(progress >= 0.999)
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
        .frame(height: height)
        .onAppear {
            merged = showsClear ? 0 : 1
            dragOffset = .zero
        }
        .onChange(of: showsClear) { _, isShowingClear in
            if reduceMotion {
                merged = isShowingClear ? 0 : 1
                dragOffset = .zero
            } else {
                withAnimation(GlassActionStyle.mergeSpring) {
                    merged = isShowingClear ? 0 : 1
                    dragOffset = .zero
                }
            }
        }
    }

    private func clearButton(size: CGFloat, progress: CGFloat) -> some View {
        let presence = 1 - smoothstep(0.40, 0.90, progress)

        return Button(action: onClear) {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.38, weight: .medium))
                .foregroundColor(themeManager.textPrimary)
                .frame(width: size, height: size)
                .background {
                    if themeManager.liquidGlassEnabled {
                        Color.clear
                            .liquidGlassSurface(
                                cornerRadius: size / 2,
                                live: true,
                                interactive: true,
                                showsRim: !themeManager.isDarkMode
                            )
                    } else {
                        Circle()
                            .fill(themeManager.surfacePrimary.opacity(0.32))
                            .overlay(
                                Circle()
                                    .strokeBorder(themeManager.hairline(0.14), lineWidth: 0.6)
                            )
                    }
                }
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.9))
        .opacity(Double(presence))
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

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * min(max(t, 0), 1)
    }

    private func smoothstep(_ lower: CGFloat, _ upper: CGFloat, _ value: CGFloat) -> CGFloat {
        let t = min(max((value - lower) / (upper - lower), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
