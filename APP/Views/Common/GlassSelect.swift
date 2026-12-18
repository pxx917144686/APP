import SwiftUI

struct GlassSelectOption: Identifiable {
    let id: String
    let label: String
    var isDisabled: Bool = false

    init(_ label: String, id: String? = nil, disabled: Bool = false) {
        self.id = id ?? label
        self.label = label
        self.isDisabled = disabled
    }
}

struct GlassSelect: View {
    let label: String
    let placeholder: String
    let options: [GlassSelectOption]
    @Binding var value: String?
    var onTap: (() -> Void)? = nil

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var neckVisible = false
    @State private var itemsAppeared = false

    private var selectedLabel: String {
        guard let value else { return placeholder }
        return options.first { $0.id == value }?.label ?? placeholder
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.app(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textSecondary)

            Button {
                expanded ? collapse() : expand()
                onTap?()
            } label: {
                HStack(spacing: 8) {
                    Text(selectedLabel)
                        .font(.app(size: 14))
                        .foregroundStyle(value == nil ? themeManager.textSecondary : themeManager.textPrimary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .liquidGlassSurface(cornerRadius: 12, clear: true, live: true, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(selectedLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { expanded ? collapse() : expand() }

            if expanded {
                neck

                menu
                    .transition(
                        .scale(scale: 0.62, anchor: .top)
                        .combined(with: .opacity)
                    )
                    .zIndex(1)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.76), value: expanded)
    }

    private var neck: some View {
        Capsule()
            .fill(
                themeManager.liquidGlassEnabled
                    ? AnyShapeStyle(themeManager.glassMaterial)
                    : AnyShapeStyle(themeManager.surfacePrimary)
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
            .frame(width: 22, height: neckVisible ? 14 : 0)
            .opacity(neckVisible ? 1 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 24)
            .animation(.spring(response: 0.18, dampingFraction: 0.8), value: neckVisible)
    }

    private var menu: some View {
        VStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                row(option)
                    .opacity(itemsAppeared ? 1 : 0)
                    .offset(y: itemsAppeared ? 0 : 9)
                    .blur(radius: itemsAppeared ? 0 : 2.5)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeOut(duration: 0.2).delay(Double(index) * 0.045),
                        value: itemsAppeared
                    )
            }
        }
        .padding(.vertical, 4)
        .liquidGlassSurface(cornerRadius: 12, clear: true, live: true, interactive: true)
    }

    private func row(_ option: GlassSelectOption) -> some View {
        Button {
            guard !option.isDisabled else { return }
            withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                value = option.id
            }
            Haptics.soft()
            collapse()
        } label: {
            HStack {
                Text(option.label)
                    .font(.app(size: 14))
                Spacer(minLength: 0)
                if value == option.id {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                }
            }
            .foregroundStyle(
                option.isDisabled
                    ? themeManager.textTertiary
                    : (value == option.id ? themeManager.accentColor : themeManager.textPrimary)
            )
            .padding(.horizontal, 14)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(option.isDisabled)
    }

    private func expand() {
        guard !expanded else { return }
        SoundEffects.play(.pop)
        expanded = true
        guard !reduceMotion else {
            itemsAppeared = true
            return
        }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.8).delay(0.06)) {
            neckVisible = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(.easeOut(duration: 0.16)) {
                neckVisible = false
            }
            itemsAppeared = true
        }
    }

    private func collapse() {
        guard expanded else { return }
        SoundEffects.play(.dismiss)
        itemsAppeared = false
        neckVisible = false
        expanded = false
    }
}
