import SwiftUI
import UIKit
enum RiseSpec {
    static let dim: Double = 0.35
    static let paneRadius: CGFloat = 38
    static let panePaddingH: CGFloat = 22
    static let panePaddingTop: CGFloat = 23
    static let panePaddingBottom: CGFloat = 14
    static let buttonHeight: CGFloat = 48
    static let buttonGap: CGFloat = 10
    static let riseSpring = Animation.spring(response: 0.6, dampingFraction: 0.6)
    static let exitScale: CGFloat = 0.97
}
struct LiquidGlassDialog<Pane: View>: View {
    @Binding var isPresented: Bool
    var title: String = ""
    var message: String = ""
    @ViewBuilder var pane: () -> Pane
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var shown = false
    var body: some View {
        ZStack {
            if isPresented {
                Color.black
                    .opacity(shown ? RiseSpec.dim : 0)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                VStack(spacing: 16) {
                    if !title.isEmpty {
                        Text(title)
                            .font(.app(size: 17, weight: .bold))
                            .multilineTextAlignment(.center)
                    }
                    if !message.isEmpty {
                        Text(message)
                            .font(.app(size: 13))
                            .opacity(0.75)
                            .multilineTextAlignment(.center)
                    }
                    pane()
                }
                .padding(.horizontal, RiseSpec.panePaddingH)
                .padding(.top, RiseSpec.panePaddingTop)
                .padding(.bottom, RiseSpec.panePaddingBottom)
                .frame(maxWidth: 300)
                .background {
                    GlassSurface(cornerRadius: RiseSpec.paneRadius, showsHighlight: true) {
                        Color.clear
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: RiseSpec.paneRadius, style: .continuous))
                .shadow(color: Color.black.opacity(0.28), radius: 24, y: 10)
                .scaleEffect(shown ? 1 : 0.92)
                .opacity(shown ? 1 : 0)
            }
        }
        .animation(.easeOut(duration: 0.2), value: isPresented)
        .glassOnChange(of: isPresented) { presented in
            if presented {
                shown = false
                withAnimation(RiseSpec.riseSpring) { shown = true }
            } else {
                withAnimation(.spring(response: 0.15, dampingFraction: 1).speed(1.4)) {
                    shown = false
                }
            }
        }
    }
    private func close() {
        isPresented = false
    }
}
struct LiquidGlassSearchField: View {
    @Binding var text: String
    var layers: [LiquidGlassSearchLayer] = []
    var placeholder: String = "搜索"
    @EnvironmentObject private var themeManager: ThemeManager
    @FocusState private var focused: Bool
    @State private var budding = false
    @State private var budTimer: DispatchWorkItem?
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.app(size: 14, weight: .semibold))
                .foregroundColor(themeManager.textPrimary.opacity(0.5))
            TextField(placeholder, text: $text)
                .font(.app(size: 14))
                .focused($focused)
                .textFieldStyle(.plain)
            if !text.isEmpty {
                droplet(icon: "xmark.circle.fill", tint: .gray) {
                    text = ""
                }
                .transition(.scale(scale: 0.2).combined(with: .opacity))
            } else {
                ForEach(layers.indices, id: \.self) { i in
                    let layer = layers[i]
                    if budding {
                        droplet(icon: layer.icon, tint: layer.tint) {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                                budding = false
                            }
                            layer.onPick()
                        }
                        .transition(.scale(scale: 0.2, anchor: .trailing).combined(with: .opacity))
                        .transition(.move(edge: .trailing))
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            GlassSurface(cornerRadius: 14, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(.spring(response: 0.45, dampingFraction: 0.6), value: budding)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: text.isEmpty)
        .glassOnChange(of: focused) { isFocused in
            budTimer?.cancel()
            if isFocused, text.isEmpty, !layers.isEmpty {
                let t = DispatchWorkItem {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) {
                        budding = true
                    }
                }
                budTimer = t
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: t)
            } else {
                budding = false
            }
        }
    }
    @ViewBuilder
    private func droplet(icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.15))
                    .overlay(Circle().strokeBorder(tint.opacity(0.3), lineWidth: 0.8))
                Image(systemName: icon)
                    .font(.app(size: 12, weight: .semibold))
                    .foregroundColor(tint)
            }
            .frame(width: 28, height: 28)
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 0.94))
    }
}
struct LiquidGlassSearchLayer {
    var icon: String
    var tint: Color
    var onPick: () -> Void
}
struct LiquidGlassInput: View {
    @Binding var text: String
    var placeholder: String = ""
    var validate: ((String) -> Bool)? = nil
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var shakeCount = 0
    @State private var dropletOut = false
    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .font(.app(size: 14))
                .textFieldStyle(.plain)
            if dropletOut {
                Button {
                    text = ""
                } label: {
                    ZStack {
                        Circle()
                            .fill(themeManager.textPrimary.opacity(0.12))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.8))
                        Image(systemName: "xmark")
                            .font(.app(size: 11, weight: .bold))
                            .foregroundColor(themeManager.textPrimary.opacity(0.6))
                    }
                    .frame(width: 24, height: 24)
                }
                .buttonStyle(LiquidGlassPressStyle(swell: 0.92))
                .transition(.scale(scale: 0.1, anchor: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            GlassSurface(cornerRadius: 13, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .modifier(ShakeEffect(shakes: shakeCount))
        .animation(.spring(response: 0.4, dampingFraction: 0.55), value: dropletOut)
        .glassOnChange(of: text) { value in
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) {
                dropletOut = !value.isEmpty
            }
        }
    }
    public func shakeIfInvalid() {
        if let validate, !validate(text) {
            shakeCount += 1
        }
    }
}
struct ShakeEffect: ViewModifier {
    var shakes: Int
    @State private var offset: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .glassOnChange(of: shakes) { _ in
                guard shakes > 0 else { return }
                withAnimation(.easeInOut(duration: 0.07)) { offset = -8 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) {
                    withAnimation(.easeInOut(duration: 0.07)) { offset = 8 }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    withAnimation(.easeInOut(duration: 0.07)) { offset = -5 }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.21) {
                    withAnimation(.easeOut(duration: 0.07)) { offset = 0 }
                }
            }
    }
}
struct LiquidGlassRangeSlider: View {
    @Binding var range: ClosedRange<Double>
    var bounds: ClosedRange<Double> = 0...1
    var tint: Color = .blue
    @State private var held = false
    @State private var activeThumb: Int = 0
    private let trackH: CGFloat = 6
    private let thumbSize: CGFloat = 26
    private var span: Double { bounds.upperBound - bounds.lowerBound }
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - thumbSize
            let lowerX = CGFloat((range.lowerBound - bounds.lowerBound) / span) * w
            let upperX = CGFloat((range.upperBound - bounds.lowerBound) / span) * w
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: held ? trackH * 1.8 : trackH)
                Capsule()
                    .fill(tint.opacity(0.75))
                    .frame(width: upperX - lowerX + thumbSize, height: held ? trackH * 1.8 : trackH)
                    .offset(x: lowerX)
                thumb(x: lowerX)
                    .gesture(drag(at: 0, width: w))
                thumb(x: upperX)
                    .gesture(drag(at: 1, width: w))
            }
            .frame(height: geo.size.height)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: held)
        }
        .frame(height: 36)
    }
    @ViewBuilder
    private func thumb(x: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(.white.opacity(0.95))
                .overlay(
                    Circle().fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.6), Color.clear],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
            if held {
                Circle()
                    .fill(.ultraThinMaterial)
                    .opacity(0.6)
            }
        }
        .frame(width: thumbSize, height: thumbSize)
        .scaleEffect(held ? 1.22 : 1)
        .offset(x: x)
        .shadow(color: Color.black.opacity(0.2), radius: held ? 8 : 4, y: 2)
    }
    private func drag(at index: Int, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                held = true
                activeThumb = index
                let v = Double(min(max(value.location.x - thumbSize / 2, 0), width)) / width
                let val = bounds.lowerBound + v * span
                if index == 0 {
                    range = min(val, range.upperBound - span * 0.05)...range.upperBound
                } else {
                    range = range.lowerBound...max(val, range.lowerBound + span * 0.05)
                }
            }
            .onEnded { _ in
                held = false
            }
    }
}
struct LiquidGlassCheckbox: View {
    @Binding var isOn: Bool
    var tint: Color = .blue
    @State private var pop = false
    var body: some View {
        ZStack {
            Circle()
                .fill(isOn ? tint.opacity(0.85) : Color.white.opacity(0.14))
                .overlay(
                    Circle().fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.4), Color.clear],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
            Image(systemName: "checkmark")
                .font(.app(size: 12, weight: .bold))
                .foregroundColor(.white)
                .scaleEffect(pop ? 1 : 0.2)
                .opacity(isOn ? 1 : 0)
        }
        .frame(width: 26, height: 26)
        .background(Circle().fill(.ultraThinMaterial).opacity(0.5))
        .clipShape(Circle())
        .contentShape(Circle())
        .onTapGesture {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) {
                isOn.toggle()
            }
            if isOn {
                pop = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                        pop = true
                    }
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } else {
                pop = false
            }
        }
        .accessibilityLabel(isOn ? "已选中" : "未选中")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isOn.toggle() }
    }
}
struct LiquidGlassMenu<Items: View>: View {
    var label: String
    var icon: String? = nil
    @ViewBuilder var items: () -> Items
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var open = false
    @State private var neckLength: CGFloat = 0
    var body: some View {
        Button {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
                open.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.app(size: 13, weight: .semibold))
                }
                Text(label)
                    .font(.app(size: 14, weight: .semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.app(size: 10, weight: .semibold))
                    .opacity(0.5)
            }
            .foregroundColor(themeManager.accentForeground)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background {
                GlassSurface(cornerRadius: 14, showsHighlight: true) {
                    Color.clear
                }
            }
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 1.03))
        .overlay(alignment: .top) {
            if open {
                VStack(spacing: 0) {
                    NeckShape(length: neckLength)
                        .fill(Color.white.opacity(0.001))
                        .frame(width: 24, height: neckLength)
                    menuBody
                }
                .offset(y: -(menuHeight + neckLength + 6))
            }
        }
        .glassOnChange(of: open) { value in
            if value {
                neckLength = 14
                withAnimation(.easeOut(duration: 0.18)) {
                    neckLength = 2
                }
            }
        }
    }
    private let menuHeight: CGFloat = 44
    @ViewBuilder
    private var menuBody: some View {
        VStack(alignment: .leading, spacing: 2) {
            items()
        }
        .padding(8)
        .frame(width: 200, alignment: .leading)
        .background {
            GlassSurface(cornerRadius: 16, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.2), radius: 14, y: 6)
        .scaleEffect(open ? 1 : 0.6, anchor: .bottom)
        .opacity(open ? 1 : 0)
    }
}
struct NeckShape: Shape {
    var length: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - 5, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX + 5, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX + 1.5, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX - 1.5, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
enum GatherSpec {
    static let `in`: Double = 0.36
    static let haze: CGFloat = 16
}
extension View {
    func liquidGlassGather(lean: Binding<CGFloat>) -> some View {
        self
            .scaleEffect(1 - 0.015 * lean.wrappedValue)
            .offset(y: -4 * lean.wrappedValue)
    }
}
