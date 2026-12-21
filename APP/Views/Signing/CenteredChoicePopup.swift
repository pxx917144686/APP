import SwiftUI

struct CenteredChoicePopup<Content: SwiftUI.View>: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let title: String
    let subtitle: String?
    let onDismiss: () -> Void
    @SwiftUI.ViewBuilder var content: Content

    @SwiftUI.Environment(\.colorScheme) private var colorScheme
    @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentAppeared = false

    var body: some SwiftUI.View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.55 : 0.35)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.app(size: 16, weight: .bold))
                            .foregroundStyle(.primary)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.app(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(themeManager.subtleFill(0.06)))
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 8) {
                    content
                }
                // 模式 f：面板展开大半后，内部条目再淡入（减弱动态时直接显示）
                .opacity(contentAppeared ? 1 : 0)
                .offset(y: contentAppeared ? 0 : 6)
                .animation(AppMotion.quick, value: contentAppeared)

                Button(action: onDismiss) {
                    Text("cancel".localized)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(themeManager.subtleFill(0.05))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .frame(maxWidth: 330)
            .liquidGlassSurface(cornerRadius: AppCorner.r(20), live: true, interactive: false)
            .padding(.horizontal, 22)
            .onAppear {
                guard !reduceMotion else {
                    contentAppeared = true
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                    contentAppeared = true
                }
            }
        }
        .transition(.scale(scale: 0.9, anchor: .center).combined(with: .opacity))
    }
}

struct CenteredChoiceRow: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let icon: String
    let title: String
    let subtitle: String
    let tint: Color
    let action: () -> Void

    @SwiftUI.Environment(\.colorScheme) private var colorScheme

    var body: some SwiftUI.View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(tint.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.app(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.app(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(themeManager.subtleFill(colorScheme == .dark ? 0.06 : 0.04))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
