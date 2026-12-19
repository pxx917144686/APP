import Combine
import SwiftUI
import UIKit
struct LiquidGlassButton: View {
    let title: String
    var systemImage: String? = nil
    var tint: Color? = nil
    var cornerRadius: CGFloat = 14
    let action: () -> Void
    @Environment(ThemeManager.self) private var themeManager
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.app(size: 14, weight: .semibold))
                }
                Text(title)
                    .font(.app(size: 15, weight: .semibold))
            }
            .foregroundColor(tint ?? themeManager.accentForeground)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background {
                GlassSurface(cornerRadius: cornerRadius, showsHighlight: true) {
                    Color.clear
                }
            }
        }
        .buttonStyle(LiquidGlassPressStyle())
    }
}
struct LiquidGlassPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var swell: CGFloat = 1.04
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? swell : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.09, dampingFraction: 0.7),
                value: configuration.isPressed
            )
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Haptics.soft() }
            }
    }
}
struct LiquidGlassTabs<Option: Hashable>: View {
    enum TabSize { case sm, md, lg }
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option
    var size: TabSize = .md
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var totalWidth: CGFloat = 0
    @State private var lensCenterX: CGFloat = 0
    @State private var lensReady = false

    private var metrics: (font: CGFloat, hpad: CGFloat, vpad: CGFloat, outer: CGFloat, spacing: CGFloat, radius: CGFloat) {
        switch size {
        case .sm: return (11, 10, 5, 3, 3, 14)
        case .md: return (13, 14, 7, 4, 4, 18)
        case .lg: return (15, 18, 9, 4, 4, 22)
        }
    }

    private var segmentWidth: CGFloat {
        let m = metrics
        let count = CGFloat(max(options.count, 1))
        return (totalWidth - m.outer * 2 - m.spacing * (count - 1)) / count
    }

    private func segmentCenterX(_ index: Int) -> CGFloat {
        let m = metrics
        return m.outer + segmentWidth * (CGFloat(index) + 0.5) + m.spacing * CGFloat(index)
    }

    private func syncLens(animated: Bool) {
        guard let index = options.firstIndex(of: selection) else { return }
        let target = segmentCenterX(index)
        guard lensReady else {
            lensCenterX = target
            return
        }
        if animated, !reduceMotion {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                lensCenterX = target
            }
        } else {
            lensCenterX = target
        }
    }

    private func bendValues(_ index: Int) -> (offsetX: CGFloat, scaleX: CGFloat, scaleY: CGFloat) {
        guard lensReady, !reduceMotion, segmentWidth > 1 else { return (0, 1, 1) }
        let dx = segmentCenterX(index) - lensCenterX
        let band = max(segmentWidth * 0.55, 20)
        let t = exp(-pow((abs(dx) - segmentWidth * 0.45) / band, 2))
        guard t > 0.01 else { return (0, 1, 1) }
        let sign: CGFloat = dx >= 0 ? -1 : 1
        return (sign * 2.5 * t, 1 - 0.05 * t, 1 + 0.06 * t)
    }

    var body: some View {
        let m = metrics
        ZStack {
            if lensReady {
                Capsule()
                    .fill(themeManager.accentColor.opacity(0.14))
                    .overlay {
                        Capsule().strokeBorder(themeManager.accentColor.opacity(0.22), lineWidth: 0.8)
                    }
                    .frame(width: segmentWidth, height: m.font + m.vpad * 2 + 2)
                    .offset(x: lensCenterX - totalWidth / 2)
            }
            HStack(spacing: m.spacing) {
                ForEach(Array(options.enumerated()), id: \.element) { index, option in
                    let isSelected = option == selection
                    let bendAmount = bendValues(index)
                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                            selection = option
                        }
                        Haptics.soft()
                    } label: {
                        Text(label(option))
                            .font(.app(size: m.font, weight: isSelected ? .semibold : .medium))
                            .foregroundColor(isSelected ? themeManager.accentForeground : themeManager.textPrimary.opacity(0.62))
                            .scaleEffect(x: bendAmount.scaleX, y: bendAmount.scaleY)
                            .offset(x: bendAmount.offsetX)
                            .padding(.horizontal, m.hpad)
                            .padding(.vertical, m.vpad)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
        }
        .padding(m.outer)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        totalWidth = proxy.size.width
                        syncLens(animated: false)
                        lensReady = true
                    }
                    .onChange(of: proxy.size.width) { _, new in
                        totalWidth = new
                        syncLens(animated: false)
                    }
            }
        }
        .background {
            GlassSurface(cornerRadius: m.radius, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(Capsule())
        .onChange(of: selection) { _, _ in
            syncLens(animated: true)
        }
    }
}
struct LiquidGlassBadge: View {
    let text: String
    var tint: Color = .blue
    var width: CGFloat = 64
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flowing = false
    private var unit: String { " \(text)  ▪" }
    var body: some View {
        ZStack {
            Capsule()
                .fill(tint.opacity(0.82))
                .background {
                    if themeManager.liquidGlassEnabled {
                        Capsule().fill(themeManager.glassMaterial)
                    } else {
                        Capsule().fill(themeManager.surfacePrimary)
                    }
                }
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
            HStack(spacing: 0) {
                Text(unit + unit + unit)
                    .font(.app(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize()
            }
            .offset(x: flowing ? -80 : 0)
            .frame(width: width, alignment: .leading)
            .clipped()
            .accessibilityHidden(true)
            if reduceMotion {
                Text(text)
                    .font(.app(size: 11, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: width, height: 22)
        .clipShape(Capsule())
        .shadow(color: tint.opacity(0.35), radius: 5, y: 2)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 3.2).repeatForever(autoreverses: false)) {
                flowing = true
            }
        }
        .accessibilityLabel(text)
    }
}
struct LiquidGlassSlideToConfirm: View {
    enum SlideSize { case md, xl }
    let title: String
    let action: () -> Void
    var tint: Color = ThemeManager.shared.statusSuccess
    var size: SlideSize = .md
    var fill: Bool = true
    var mirrorTint: Color? = nil
    var successLabel: String? = nil
    var resetAfter: Double = 0.9
    var icon: String? = nil
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat = 0
    @State private var touched = false
    @State private var celebrating = false
    @State private var nudging = false
    private var thumbSize: CGFloat { size == .xl ? 54 : 44 }
    private var trackHeight: CGFloat { size == .xl ? 64 : 52 }
    private var titleFontSize: CGFloat { size == .xl ? 16 : 14 }
    private var iconFontSize: CGFloat { size == .xl ? 17 : 15 }
    private var maxDrag: CGFloat { trackHeight * 4.2 }
    private var progress: CGFloat { min(1, max(0, dragX / maxDrag)) }
    private var thumbRimColor: Color {
        if touched, dragX > 0, let mirrorTint {
            return mirrorTint
        }
        return .white.opacity(touched ? 0.6 : 0.5)
    }
    private var labelBend: (scaleX: CGFloat, scaleY: CGFloat, opacity: Double) {
        guard fill == false, !reduceMotion else { return (1, 1, 1) }
        let t = progress
        return (1 - 0.14 * t, 1 + 0.05 * t, 1 - 0.15 * t)
    }
    var body: some View {
        let label = celebrating ? (successLabel ?? title) : title
        ZStack {
            if fill {
                Capsule()
                    .fill(themeManager.surfacePrimary.opacity(0.55))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
            }
            GeometryReader { geo in
                if fill {
                    Capsule()
                        .fill(tint.opacity(0.25 + 0.2 * Double(progress)))
                        .frame(width: max(thumbSize, thumbSize + dragX), height: trackHeight - 6)
                        .position(x: (thumbSize + dragX) / 2, y: trackHeight / 2)
                        .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.8), value: dragX)
                }
            }
            Text(label)
                .font(.app(size: titleFontSize, weight: .semibold))
                .foregroundColor(themeManager.textPrimary.opacity(Double(1 - progress) * 0.85 * labelBend.opacity))
                .scaleEffect(x: labelBend.scaleX, y: labelBend.scaleY)
                .animation(.easeOut(duration: 0.13), value: progress)
                .animation(.easeOut(duration: 0.18), value: label)
            thumb
                .offset(x: thumbOffset)
                .gesture(dragGesture)
        }
        .frame(height: trackHeight)
        .background {
            GlassSurface(cornerRadius: trackHeight / 2, showsHighlight: true) {
                Color.clear
            }
        }
        .overlay {
            if celebrating {
                Capsule().strokeBorder(tint.opacity(0.6), lineWidth: 1.5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityHint("向右拖动到底部以确认")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            confirm()
        }
    }
    private var thumbOffset: CGFloat {
        dragX + (touched || reduceMotion ? 0 : (nudging ? 5 : -5))
    }
    private var thumb: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.9))
                .overlay(
                    Circle().fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.45), Color.clear],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                )
                .overlay(Circle().strokeBorder(thumbRimColor, lineWidth: touched && mirrorTint != nil ? 1.6 : 1))
                .shadow(
                    color: touched ? (mirrorTint ?? tint).opacity(0.35) : tint.opacity(0.4),
                    radius: touched && mirrorTint != nil ? 8 : 6,
                    y: 2
                )
            Image(systemName: icon ?? "chevron.right.2")
                .font(.app(size: iconFontSize, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(width: thumbSize, height: thumbSize)
        .onAppear { startIdleNudgeIfNeeded() }
    }
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if !touched {
                    withAnimation(.easeOut(duration: 0.13)) {
                        nudging = false
                    }
                }
                touched = true
                dragX = min(max(0, value.translation.width), maxDrag)
            }
            .onEnded { _ in
                if dragX >= maxDrag - 12 {
                    confirm()
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) {
                        dragX = 0
                    }
                }
            }
    }
    private func confirm() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
            celebrating = true
            dragX = 0
        }
        action()
        DispatchQueue.main.asyncAfter(deadline: .now() + resetAfter) {
            withAnimation(.easeOut(duration: 0.19)) {
                celebrating = false
            }
            touched = false
            startIdleNudgeIfNeeded()
        }
    }
    private func startIdleNudgeIfNeeded() {
        guard !touched, !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
            nudging = true
        }
    }
}
struct StaggeredLabel: View {
    let text: String
    var font: Font = .app(size: 15, weight: .semibold)
    @State private var shown = false
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { index, char in
                Text(String(char))
                    .font(font)
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 7)
                    .blur(radius: shown ? 0 : 2.5)
                    .animation(.easeOut(duration: 0.16).delay(Double(index) * 0.024), value: shown)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .id(text)
        .onAppear { shown = true }
    }
}
struct LiquidGlassToggle: View {
    @Binding var isOn: Bool
    var tint: Color = ThemeManager.shared.statusSuccess
    @Environment(ThemeManager.self) private var themeManager
    @State private var swelling = false
    private let trackW: CGFloat = 51
    private let trackH: CGFloat = 31
    private let knobSize: CGFloat = 27
    var body: some View {
        ZStack {
            Capsule()
                .fill(isOn ? tint.opacity(0.85) : themeManager.surfacePrimary.opacity(0.8))
                .overlay(Capsule().strokeBorder(Color.white.opacity(isOn ? 0.25 : 0.18), lineWidth: 0.8))
                .background {
                    if !isOn {
                        Capsule().fill(
                            themeManager.liquidGlassEnabled
                                ? AnyShapeStyle(themeManager.glassMaterial)
                                : AnyShapeStyle(themeManager.surfacePrimary)
                        )
                    }
                }
            Circle()
                .fill(.white)
                .opacity(isOn ? 0.92 : 0.98)
                .overlay(
                    Circle().fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.6), Color.clear],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                )
                .shadow(color: Color.black.opacity(0.25), radius: swelling ? 8 : 3, y: 1)
                .frame(width: knobSize, height: knobSize)
                .scaleEffect(swelling ? 1.18 : 1)
                .offset(x: isOn ? trackW / 2 - knobSize / 2 - 2 : -(trackW / 2 - knobSize / 2 - 2))
        }
        .frame(width: trackW, height: trackH)
        .background {
            GlassSurface(cornerRadius: trackH / 2, showsHighlight: false) {
                Color.clear
            }
        }
        .clipShape(Capsule())
        .contentShape(Capsule())
        .onTapGesture { toggle() }
        .accessibilityElement()
        .accessibilityLabel("开关")
        .accessibilityValue(isOn ? "开" : "关")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }
    private func toggle() {
        withAnimation(.spring(response: 0.2, dampingFraction: 0.68)) {
            isOn.toggle()
        }
        swellWhileCrossing()
    }
    private func swellWhileCrossing() {
        swelling = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.spring(response: 0.19, dampingFraction: 0.6)) {
                swelling = false
            }
        }
    }
}
struct CheckMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.12))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

#Preview("SlideToConfirm · 闹钟") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager
        @State private var now = Date()
        private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
        private let snoozeTint = Color(hex: "#F97316")

        private var clockText: String {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return f.string(from: now)
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 8) {
                    Image(systemName: "alarm")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(themeManager.textSecondary)
                    Text("Time to wake up")
                        .font(.app(size: 17))
                        .foregroundStyle(themeManager.textSecondary)
                }
                Text(clockText)
                    .font(.system(size: 64, weight: .semibold, design: .default))
                    .monospacedDigit()
                    .foregroundStyle(themeManager.textPrimary)

                VStack(spacing: 12) {
                    Button {
                        Haptics.soft()
                    } label: {
                        Text("Snooze")
                            .font(.app(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 88)
                            .background(Capsule().fill(snoozeTint))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(LiquidGlassPressStyle(swell: 0.97))

                    LiquidGlassSlideToConfirm(
                        title: "Slide to stop",
                        action: {},
                        tint: themeManager.accentColor,
                        size: .xl,
                        fill: false,
                        mirrorTint: snoozeTint,
                        successLabel: "Stopped",
                        resetAfter: 2.6,
                        icon: "stop.fill"
                    )
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(themeManager.backgroundPrimary)
            .onReceive(timer) { now = $0 }
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
