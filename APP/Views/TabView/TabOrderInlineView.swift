import SwiftUI

struct TabOrderInlineView: View {
    @ObservedObject private var store = TabOrderStore.shared
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager

    private var visibleTabs: [TabEnum] {
        if tabBarStyleManager.currentStyle == .floatingCard {
            return store.order.filter { $0 != .search }
        }
        return store.order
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
                Text("tab_order_hint_buttons".localized)
                    .font(.app(size: 11))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                Button {
                    store.reset()
                    SoundEffects.play(.tick)
                } label: {
                    Text("tab_order_reset".localized)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(themeManager.accentColor.opacity(0.14)))
                }
                .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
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

            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title)
                    .font(.app(size: 16))
                    .foregroundStyle(themeManager.textPrimary)

                if tab == .search {
                    Text("tab_order_search_hint".localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                }
            }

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
                }
                .buttonStyle(PressScaleButtonStyle(scale: 0.9))
                .disabled(index == 0)
                .opacity(index == 0 ? 0.35 : 1)

                Button {
                    move(index: index, up: false)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(themeManager.accentColor.opacity(0.12)))
                        .foregroundStyle(themeManager.accentForeground)
                }
                .buttonStyle(PressScaleButtonStyle(scale: 0.9))
                .disabled(index == visibleTabs.count - 1)
                .opacity(index == visibleTabs.count - 1 ? 0.35 : 1)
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
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                store.move(from: IndexSet(integer: from), to: to)
            }
        } else {
            guard index < tabs.count - 1,
                  let to = store.order.firstIndex(of: tabs[index + 1]) else { return }
            let destination = to > from ? to + 1 : to
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                store.move(from: IndexSet(integer: from), to: destination)
            }
        }
        SoundEffects.play(.tick)
    }
}
