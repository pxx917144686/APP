import SwiftUI

struct SigningSectionCard<Content: SwiftUI.View>: SwiftUI.View {
    let title: String
    let icon: String
    var count: Int?
    let accent: Color
    var initiallyCollapsed: Bool = false
    var allowsCollapse: Bool = true
    @SwiftUI.ViewBuilder var content: () -> Content
    @Environment(ThemeManager.self) private var themeManager
    @State private var collapsed: Bool = false

    init(
        title: String,
        icon: String,
        count: Int? = nil,
        accent: Color,
        initiallyCollapsed: Bool = false,
        allowsCollapse: Bool = true,
        @SwiftUI.ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.icon = icon
        self.count = count
        self.accent = accent
        self.initiallyCollapsed = initiallyCollapsed
        self.allowsCollapse = allowsCollapse
        self.content = content
        _collapsed = State(initialValue: initiallyCollapsed)
    }

    private var headerContent: some SwiftUI.View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(themeManager.accentForeground)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(accent.opacity(0.12))
                )
            Text(title)
                .font(.app(size: 12.5, weight: .bold))
                .foregroundStyle(themeManager.textPrimary)
            if let count, count > 0 {
                Text("\(count)")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(themeManager.accentForeground)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(accent.opacity(0.12)))
            }
            Spacer(minLength: 4)
            if allowsCollapse {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
                    .rotationEffect(.degrees(collapsed ? -90 : 0))
            }
        }
    }

    var body: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 12) {
            if allowsCollapse {
                Button {
                    SoundEffects.play(.bloom)
                    withAnimation(.easeInOut(duration: 0.14)) { collapsed.toggle() }
                } label: {
                    headerContent
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                headerContent
            }

            if allowsCollapse && collapsed {
                EmptyView()
            } else {
                Rectangle()
                    .fill(themeManager.hairline(0.07))
                    .frame(height: 0.5)

                content()
            }
        }
        .padding(14)
        .liquidGlassSurface(cornerRadius: AppCorner.r(18), clear: true, live: true)
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(18), style: .continuous)
                .strokeBorder(themeManager.subtleFill(0.06), lineWidth: 0.5)
        )
    }
}

struct SigningMetricTile: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let title: String
    let value: String
    var tint: Color?

    var body: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.app(size: 8.5))
                .foregroundStyle(themeManager.textSecondary)
                .lineLimit(1)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint ?? themeManager.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(themeManager.subtleFill(0.04))
        )
    }
}

struct SigningEmptyRow: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let icon: String
    let title: String
    let actionTitle: String
    let accent: Color
    let action: () -> Void

    var body: some SwiftUI.View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(accent.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(accent.opacity(0.10))
                    )
                Text(title)
                    .font(.app(size: 12, weight: .medium))
                    .foregroundStyle(themeManager.textPrimary)
                Spacer(minLength: 4)
                Text(actionTitle)
                    .font(.app(size: 10, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(themeManager.subtleFill(0.03))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SigningMetaText: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let title: String
    let value: String
    var warning: Bool = false

    var body: some SwiftUI.View {
        HStack(spacing: 3) {
            Text(title)
                .font(.app(size: 8.5))
                .foregroundStyle(themeManager.textSecondary)
            Text(value)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(warning ? ThemeManager.shared.statusDanger : themeManager.textPrimary.opacity(0.82))
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(themeManager.subtleFill(0.04)))
    }
}

struct SigningLabeledField: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let title: String
    @Binding var text: String
    let mono: Bool
    let colorScheme: ColorScheme

    var body: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.app(size: 9.5, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)
            TextField(title, text: $text)
                .font(.app(size: 12.5, design: mono ? .monospaced : .default))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(themeManager.subtleFill(colorScheme == .dark ? 0.06 : 0.04))
                )
        }
    }
}

struct SigningIssue: Identifiable {
    let id = UUID()
    let text: String
    let isError: Bool
}
