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
                reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.6),
                value: configuration.isPressed
            )
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Haptics.soft() }
            }
    }
}
struct LiquidGlassTabs<Option: Hashable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option
    @Namespace private var lens
    @Environment(ThemeManager.self) private var themeManager
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                        selection = option
                    }
                } label: {
                    Text(label(option))
                        .font(.app(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(isSelected ? themeManager.accentForeground : themeManager.textPrimary.opacity(0.62))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(themeManager.accentColor.opacity(0.14))
                                    .matchedGeometryEffect(id: "lens", in: lens)
                                    .overlay {
                                        Capsule().strokeBorder(themeManager.accentColor.opacity(0.22), lineWidth: 0.8)
                                    }
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background {
            GlassSurface(cornerRadius: 18, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(Capsule())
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
    let title: String
    let action: () -> Void
    var tint: Color = .green
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat = 0
    @State private var touched = false
    @State private var celebrating = false
    @State private var nudging = false
    private let thumbSize: CGFloat = 44
    private let trackHeight: CGFloat = 52
    private var maxDrag: CGFloat { trackHeight * 4.2 }
    private var progress: CGFloat { min(1, max(0, dragX / maxDrag)) }
    var body: some View {
        ZStack {
            Capsule()
                .fill(themeManager.surfacePrimary.opacity(0.55))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
            GeometryReader { geo in
                Capsule()
                    .fill(tint.opacity(0.25 + 0.2 * Double(progress)))
                    .frame(width: max(thumbSize, thumbSize + dragX), height: trackHeight - 6)
                    .position(x: (thumbSize + dragX) / 2, y: trackHeight / 2)
                    .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.8), value: dragX)
            }
            Text(title)
                .font(.app(size: 14, weight: .semibold))
                .foregroundColor(themeManager.textPrimary.opacity(Double(1 - progress) * 0.85))
                .animation(.easeOut(duration: 0.13), value: progress)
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
        .accessibilityLabel(title)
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
                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            Image(systemName: "chevron.right.2")
                .font(.app(size: 15, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(width: thumbSize, height: thumbSize)
        .shadow(color: tint.opacity(0.4), radius: 6, y: 2)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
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
struct LiquidGlassActionButton: View {
    let title: String
    let doneTitle: String
    let action: () async -> Void
    var tint: Color? = nil
    enum Phase { case idle, working, done }
    @State private var phase: Phase = .idle
    @Environment(ThemeManager.self) private var themeManager
    var body: some View {
        Button {
            guard phase == .idle else { return }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.72)) {
                phase = .working
            }
            Task { @MainActor in
                await action()
                withAnimation(.spring(response: 0.25, dampingFraction: 0.72)) {
                    phase = .done
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    withAnimation(.easeInOut(duration: 0.19)) {
                        phase = .idle
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                phaseContent
                Spacer(minLength: 0)
                trailingDroplet
            }
            .padding(.leading, 18)
            .padding(.trailing, 5)
            .padding(.vertical, 5)
            .frame(height: 46)
            .frame(maxWidth: .infinity)
            .background {
                GlassSurface(cornerRadius: 16, showsHighlight: true) {
                    Color.clear
                }
            }
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 1.02))
        .disabled(phase != .idle)
        .opacity(phase == .idle ? 1 : 0.96)
    }
    @ViewBuilder
    private var phaseContent: some View {
        switch phase {
        case .idle:
            Text(title)
                .font(.app(size: 15, weight: .semibold))
                .foregroundColor(tint ?? themeManager.accentForeground)
        case .working:
            ProgressView()
                .controlSize(.regular)
            Text(title + "…")
                .font(.app(size: 15, weight: .semibold))
                .foregroundColor(themeManager.textPrimary.opacity(0.7))
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
            Text(doneTitle)
                .font(.app(size: 15, weight: .semibold))
                .foregroundColor(themeManager.textPrimary)
        }
    }
    @ViewBuilder
    private var trailingDroplet: some View {
        ZStack {
            Circle()
                .fill((tint ?? themeManager.accentColor).opacity(0.16))
                .overlay(
                    Circle().strokeBorder((tint ?? themeManager.accentColor).opacity(0.3), lineWidth: 0.8)
                )
            Image(systemName: "arrow.right")
                .font(.app(size: 13, weight: .bold))
                .foregroundColor(tint ?? themeManager.accentForeground)
                .opacity(phase == .done ? 0 : 1)
        }
        .frame(width: 36, height: 36)
        .scaleEffect(phase == .working ? 0.35 : 1)
        .opacity(phase == .done ? 0 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.6), value: phase)
    }
}
struct LiquidGlassToggle: View {
    @Binding var isOn: Bool
    var tint: Color = .green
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
