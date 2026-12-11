import SwiftUI

struct TabOrderSettingsView: View {
    @ObservedObject private var store = TabOrderStore.shared
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        Group {
            if #available(iOS 27.0, *) {
                reorderableList
            } else {
                legacyList
            }
        }
        .navigationTitle("tab_order_title".localized)
        .navigationBarTitleDisplayMode(.inline)
    }

    @available(iOS 27.0, *)
    private var reorderableList: some View {
        List {
            Section {
                ForEach(store.order) { tab in
                    row(tab)
                }
                .reorderable()
            } footer: {
                Text("tab_order_hint".localized)
            }

            Section {
                resetButton
            }
        }
        .reorderContainer(for: TabEnum.self) { difference in
            store.apply(difference)
        }
        .listRowBackground(Color.clear)
        .glassListBackground()
    }

    private var legacyList: some View {
        List {
            Section {
                ForEach(store.order) { tab in
                    row(tab)
                }
                .onMove { source, destination in
                    store.move(from: source, to: destination)
                }
            } footer: {
                Text("tab_order_hint".localized)
            }

            Section {
                resetButton
            }
        }
        .environment(\.editMode, .constant(.active))
        .listRowBackground(Color.clear)
        .glassListBackground()
    }

    private func row(_ tab: TabEnum) -> some View {
        HStack(spacing: 12) {
            Image(systemName: tab.icon)
                .font(.system(size: 15))
                .foregroundStyle(themeManager.accentColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title)
                    .font(.app(size: 16))

                if tab == .search {
                    Text("tab_order_search_hint".localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                }
            }

            Spacer()
        }
        .padding(.vertical, 2)
    }

    private var resetButton: some View {
        Button {
            store.reset()
        } label: {
            Text("tab_order_reset".localized)
                .foregroundStyle(themeManager.accentColor)
        }
    }
}
