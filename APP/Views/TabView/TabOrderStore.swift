import Foundation
import SwiftUI

@MainActor
final class TabOrderStore: ObservableObject {
    static let shared = TabOrderStore()

    static let reorderable: [TabEnum] = [.settings, .downloads, .testflight, .sign, .search]

    @Published private(set) var order: [TabEnum]

    private let storageKey = "tab_order_v5"

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: storageKey) ?? []
        var restored = saved.compactMap(TabEnum.init(rawValue:))
        restored = restored.filter { Self.reorderable.contains($0) }
        for (index, tab) in Self.reorderable.enumerated() where !restored.contains(tab) {
            restored.insert(tab, at: min(index, restored.count))
        }
        order = restored
    }

    func move(from source: IndexSet, to destination: Int) {
        order.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    @available(iOS 27.0, *)
    func apply(_ difference: ReorderDifference<TabEnum.ID, ReorderableSingleCollectionIdentifier>) {
        var values = order
        let movingIDs = Set(difference.sources)
        let moving = values.filter { movingIDs.contains($0.id) }
        values.removeAll { movingIDs.contains($0.id) }
        let index: Int
        switch difference.destination.position {
        case .before(let id):
            index = values.firstIndex { $0.id == id } ?? values.endIndex
        case .end:
            index = values.endIndex
        }
        values.insert(contentsOf: moving, at: index)
        order = values
        persist()
    }

    func reset() {
        order = Self.reorderable
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(order.map(\.rawValue), forKey: storageKey)
    }
}
