import SwiftUI
import UIKit

struct HostedCollectionItem<Value: Identifiable>: Hashable where Value.ID: Hashable {
    let value: Value

    func hash(into hasher: inout Hasher) {
        hasher.combine(value.id)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.value.id == rhs.value.id
    }
}

struct HostedCollectionList<Item: Identifiable, Row: View>: UIViewRepresentable where Item.ID: Hashable {
    typealias Box = HostedCollectionItem<Item>

    let items: [Item]
    let refreshAction: (() async -> Void)?
    let row: (Item) -> Row

    init(items: [Item], refresh: (() async -> Void)? = nil, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.refreshAction = refresh
        self.row = row
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(row: row, refresh: refreshAction)
    }

    func makeUIView(context: Context) -> UICollectionView {
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.backgroundColor = .clear
        configuration.showsSeparators = false
        let layout = UICollectionViewCompositionalLayout.list(using: configuration)

        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .onDrag
        collectionView.delegate = context.coordinator

        let coordinator = context.coordinator
        let registration = UICollectionView.CellRegistration<UICollectionViewCell, Box> { [weak coordinator] cell, _, box in
            cell.contentView.backgroundColor = .clear
            cell.backgroundView = nil
            cell.selectedBackgroundView = nil
            cell.contentConfiguration = UIHostingConfiguration {
                coordinator?.row(box.value)
            }
            .margins(.all, 0)
            .background(.clear)
        }
        context.coordinator.registration = registration

        let dataSource = UICollectionViewDiffableDataSource<Int, Box>(collectionView: collectionView) { collectionView, indexPath, box in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: box)
        }
        context.coordinator.dataSource = dataSource

        if refreshAction != nil {
            let control = UIRefreshControl()
            control.addTarget(context.coordinator, action: #selector(Coordinator.didRefresh), for: .valueChanged)
            collectionView.refreshControl = control
        }

        applySnapshot(to: collectionView, animated: false, context: context)
        return collectionView
    }

    func updateUIView(_ collectionView: UICollectionView, context: Context) {
        context.coordinator.row = row
        context.coordinator.refresh = refreshAction
        applySnapshot(to: collectionView, animated: true, context: context)
    }

    private func applySnapshot(to collectionView: UICollectionView, animated: Bool, context: Context) {
        guard let dataSource = context.coordinator.dataSource else { return }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Box>()
        snapshot.appendSections([0])
        snapshot.appendItems(items.map(Box.init), toSection: 0)
        dataSource.apply(snapshot, animatingDifferences: animated && !collectionView.isDragging)
    }

    final class Coordinator: NSObject, UICollectionViewDelegate {
        var row: (Item) -> Row
        var refresh: (() async -> Void)?
        var registration: UICollectionView.CellRegistration<UICollectionViewCell, Box>?
        var dataSource: UICollectionViewDiffableDataSource<Int, Box>?

        init(row: @escaping (Item) -> Row, refresh: (() async -> Void)?) {
            self.row = row
            self.refresh = refresh
        }

        @objc func didRefresh(_ control: UIRefreshControl) {
            guard let refresh else {
                control.endRefreshing()
                return
            }
            Task { @MainActor in
                await refresh()
                control.endRefreshing()
            }
        }
    }
}
