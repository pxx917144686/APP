import SwiftUI

struct TabOrderInlineView: View {
    @ObservedObject private var store = TabOrderStore.shared
    @Environment(ThemeManager.self) private var themeManager
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager

    private var visibleTabs: [TabEnum] {
        store.order.filter { $0 != .search }
    }

    private var isDefaultOrder: Bool {
        store.order == TabOrderStore.reorderable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(visibleTabs.enumerated()), id: \.element) { index, tab in
                row(tab, index: index)

                if index < visibleTabs.count - 1 {
                    Divider()
                        .overlay(themeManager.borderSecondary.opacity(0.45))
                        .padding(.leading, 16)
                }
            }

            Divider()
                .overlay(themeManager.borderSecondary.opacity(0.5))

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("tab_order_hint_buttons".localized)
                    if tabBarStyleManager.currentStyle == .floatingCard {
                        Text("tab_order_search_hint".localized)
                            .foregroundStyle(themeManager.textTertiary)
                    }
                }
                .font(.app(size: 11))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

                Spacer(minLength: 8)

                Button {
                    store.reset()
                } label: {
                    Text("tab_order_reset".localized)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(themeManager.accentColor.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
                .disabled(isDefaultOrder)
                .opacity(isDefaultOrder ? 0.4 : 1)
                .accessibilityLabel("tab_order_reset".localized)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func row(_ tab: TabEnum, index: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: tab.icon)
                .font(.system(size: 15))
                .foregroundStyle(themeManager.accentForeground)
                .frame(width: 24)

            Text(tab.title)
                .font(.app(size: 16))
                .foregroundStyle(themeManager.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Button {
                    move(index: index, up: true)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(themeManager.accentColor.opacity(0.12)))
                        .foregroundStyle(themeManager.accentForeground)
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleButtonStyle(scale: 0.9))
                .disabled(index == 0)
                .opacity(index == 0 ? 0.35 : 1)
                .accessibilityLabel("tab_order_move_up".localized + " " + tab.title)

                Button {
                    move(index: index, up: false)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(themeManager.accentColor.opacity(0.12)))
                        .foregroundStyle(themeManager.accentForeground)
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleButtonStyle(scale: 0.9))
                .disabled(index == visibleTabs.count - 1)
                .opacity(index == visibleTabs.count - 1 ? 0.35 : 1)
                .accessibilityLabel("tab_order_move_down".localized + " " + tab.title)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func move(index: Int, up: Bool) {
        let tabs = visibleTabs
        guard index >= 0, index < tabs.count,
              let from = store.order.firstIndex(of: tabs[index]) else { return }
        if up {
            guard index > 0, let to = store.order.firstIndex(of: tabs[index - 1]) else { return }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.86)) {
                store.move(from: IndexSet(integer: from), to: to)
            }
        } else {
            guard index < tabs.count - 1,
                  let to = store.order.firstIndex(of: tabs[index + 1]) else { return }
            let destination = to > from ? to + 1 : to
            withAnimation(.spring(response: 0.18, dampingFraction: 0.86)) {
                store.move(from: IndexSet(integer: from), to: destination)
            }
        }
        SoundEffects.play(.tick)
    }
}
