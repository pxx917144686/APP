import SwiftUI
import UIKit

struct GlassInput: View {
    enum InputSize { case md, lg }

    var label: String? = nil
    var placeholder: String = ""
    var icon: String? = nil
    var clearable: Bool = true
    var size: InputSize = .md
    @Binding var text: String
    var shakeTrigger: Int = 0
    var errorMessage: String? = nil
    var onMessageShownChange: ((Bool) -> Void)? = nil

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var fieldFocused: Bool
    @State private var messageVisible = false

    private var height: CGFloat { size == .lg ? 48 : 40 }
    private var font: Font { .app(size: size == .lg ? 15 : 14) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label {
                Text(label)
                    .font(.app(size: 12, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
            }

            field
                .modifier(GlassShakeEffect(animatableData: CGFloat(shakeTrigger)))
                .animation(.easeOut(duration: 0.4), value: shakeTrigger)

            if messageVisible, let errorMessage {
                GlassInputError(text: errorMessage, tint: themeManager) {
                    withAnimation(.easeOut(duration: 0.25)) {
                        messageVisible = false
                    }
                    onMessageShownChange?(false)
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .move(edge: .bottom).combined(with: .opacity)
                )
            }
        }
        .onChange(of: errorMessage) { _, newValue in
            if newValue != nil {
                messageVisible = true
                onMessageShownChange?(true)
            }
        }
        .task(id: errorMessage) {
            guard errorMessage != nil, messageVisible else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation(.easeOut(duration: 0.25)) {
                messageVisible = false
            }
            onMessageShownChange?(false)
        }
        .onChange(of: text) { _, _ in
            if messageVisible {
                withAnimation(.easeOut(duration: 0.25)) {
                    messageVisible = false
                }
                onMessageShownChange?(false)
            }
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
            }
            TextField(placeholder, text: $text)
                .font(font)
                .foregroundStyle(themeManager.textPrimary)
                .focused($fieldFocused)
                .submitLabel(.done)
            if clearable, !text.isEmpty {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        text = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(themeManager.textSecondary.opacity(0.6))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: height)
        .liquidGlassSurface(cornerRadius: height / 2, clear: true, live: true, interactive: true, showsRim: true, floating: false)
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: text.isEmpty)
        .accessibilityElement()
        .accessibilityLabel(label ?? placeholder)
        .accessibilityValue(text)
    }
}

struct GlassInputError: View {
    let text: String
    let tint: ThemeManager
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 12))
            Text(text)
                .font(.app(size: 12, weight: .medium))
        }
        .foregroundStyle(tint.textPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Capsule().fill(tint.surfacePrimary.opacity(0.9)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
        .shadow(color: Color.black.opacity(0.18), radius: 10, y: 3)
    }
}

struct GlassShakeEffect: GeometryEffect {
    var travels: CGFloat = 11
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(
                translationX: travels * sin(animatableData * .pi * shakesPerUnit * 2),
                y: 0
            )
        )
    }
}

#Preview("GlassInput · 订阅") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager
        @State private var email = ""
        @State private var shakeTrigger = 0
        @State private var errorMessage: String?
        @State private var subscribed = false
        private let blue = Color(hex: "#007AFF")

        private func submit() {
            let value = email.trimmingCharacters(in: .whitespaces)
            if value.isEmpty {
                errorMessage = "Enter your email address."
                shakeTrigger += 1
            } else if !value.contains("@"), !value.contains(".") {
                errorMessage = "Enter a valid email address."
                shakeTrigger += 1
            } else {
                errorMessage = nil
                subscribed = true
                SoundEffects.play(.rise)
                Haptics.soft()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                    subscribed = false
                }
            }
        }

        var body: some View {
            ZStack {
                LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                    .liquidLens(cornerRadius: 28, rim: 30, strength: 14)

                VStack(alignment: .leading, spacing: 10) {
                    GlassInput(
                        label: "Email",
                        placeholder: "you@example.com",
                        icon: "envelope",
                        clearable: false,
                        size: .lg,
                        text: $email,
                        shakeTrigger: shakeTrigger,
                        errorMessage: errorMessage
                    )

                    GlassButton(
                        title: subscribed ? "Subscribed" : "Subscribe",
                        size: .lg,
                        paneTint: blue,
                        action: submit
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
