import SwiftUI

struct GlassCheckbox: View {
    enum Shape: Equatable {
        case rounded
        case circle
    }

    let label: String
    @Binding var checked: Bool
    var shape: Shape = .rounded
    var onTap: (() -> Void)? = nil

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeping = false
    @State private var sweepProgress: CGFloat = 0

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.62)) {
                checked.toggle()
            }
            if checked { startSweep() }
            SoundEffects.play(checked ? .rise : .fall)
            Haptics.soft()
            onTap?()
        } label: {
            HStack(spacing: 10) {
                marker
                Text(label)
                    .font(.app(size: 14))
                    .foregroundStyle(themeManager.textPrimary)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(checked ? "a11y_on".localized : "a11y_off".localized)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.62)) {
                checked.toggle()
            }
        }
    }

    private var markerShape: AnyShape {
        shape == .circle
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder
    private var marker: some View {
        ZStack {
            markerShape
                .fill(checked ? themeManager.accentColor.opacity(0.88) : themeManager.fillPrimary.opacity(0.6))
            if sweeping {
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.8), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.6)
                    .offset(x: -geo.size.width * 0.6 + sweepProgress * geo.size.width * 1.6)
                    .animation(.easeOut(duration: 0.42), value: sweepProgress)
                }
                .clipShape(markerShape)
            }
            CheckMarkShape()
                .trim(from: 0, to: checked ? 1 : 0)
                .stroke(
                    checked ? themeManager.accentForeground : Color.clear,
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 11, height: 9)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: checked)
        }
        .frame(width: 22, height: 22)
        .animation(.spring(response: 0.24, dampingFraction: 0.7), value: checked)
        .modifier(CheckboxGlassModifier(shape: shape, checked: checked))
    }

    private func startSweep() {
        guard !reduceMotion else { return }
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            sweepProgress = 0
            sweeping = true
        }
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.42)) {
                sweepProgress = 1
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            sweeping = false
        }
    }
}

private struct CheckboxGlassModifier: ViewModifier {
    let shape: GlassCheckbox.Shape
    let checked: Bool

    @Environment(ThemeManager.self) private var themeManager

    func body(content: Content) -> some View {
        if shape == .circle {
            content
                .liquidGlassCircle(live: true, interactive: true, showsRim: !checked || !themeManager.isDarkMode)
        } else {
            content
                .liquidGlassSurface(cornerRadius: 8, clear: true, live: true, interactive: true, showsRim: !checked || !themeManager.isDarkMode, floating: false)
        }
    }
}

#Preview("GlassCheckbox") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager
        @State private var remember = true

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                GlassCheckbox(label: "Remember this device", checked: $remember)
                GlassCheckbox(label: "Circle", checked: .constant(false), shape: .circle)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
