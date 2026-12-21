import Combine
import SwiftUI
import UIKit

final class PurchasedListController: UIViewController {
    private let collectionView: UICollectionView
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private let transactions = ListTransactionQueue()
    private let refreshControl = UIRefreshControl()
    private var cancellables = Set<AnyCancellable>()

    private var itemsByID: [String: OwnedApp] = [:]
    private var currentIDs: [String] = []
    private var currentSignature: [String] = []
    private var pendingItems: [OwnedApp]?

    var onRefresh: (() async -> Void)?
    var onDownload: ((OwnedApp) -> Void)?

    init() {
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.backgroundColor = .clear
        configuration.showsSeparators = false
        let layout = UICollectionViewCompositionalLayout.list(using: configuration)

        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .onDrag
        view.allowsSelection = true
        collectionView = view

        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .clear
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        collectionView.prefetchDataSource = self
        collectionView.delegate = self
        collectionView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)

        let registration = UICollectionView.CellRegistration<OwnedAppCell, String> { [weak self] cell, _, id in
            guard let self, let app = self.itemsByID[id] else { return }
            cell.configure(app: app, downloading: self.isDownloading(app)) { [weak self] in
                self?.onDownload?(app)
            }
        }

        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) {
            collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
        }

        bind()

        if let pending = pendingItems {
            pendingItems = nil
            apply(items: pending)
        }
    }

    func apply(items: [OwnedApp]) {
        guard dataSource != nil else {
            pendingItems = items
            return
        }

        transactions.add { [weak self] complete in
            guard let self else {
                complete()
                return
            }

            let ids = items.map(\.id)
            let signature = items.map {
                "\($0.id)|\($0.bundleID)|\($0.name)|\($0.version)|\($0.iconURL?.absoluteString ?? "")"
            }

            self.itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })

            guard signature != self.currentSignature else {
                complete()
                return
            }

            if ids == self.currentIDs {
                self.currentSignature = signature
                var snapshot = self.dataSource.snapshot()
                snapshot.reconfigureItems(ids)
                self.dataSource.apply(snapshot, animatingDifferences: false, completion: complete)
                return
            }

            self.currentIDs = ids
            self.currentSignature = signature

            var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
            snapshot.appendSections([0])
            snapshot.appendItems(ids, toSection: 0)
            self.dataSource.apply(
                snapshot,
                animatingDifferences: !self.collectionView.isDragging,
                completion: complete
            )
        }
    }

    private func bind() {
        UnifiedDownloadManager.shared.$downloadRequests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshVisibleDownloadState()
            }
            .store(in: &cancellables)

        ThemeManager.shared.themeDidChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applyThemeChange()
            }
            .store(in: &cancellables)
    }

    private func applyThemeChange() {
        OwnedAppCell.invalidateFonts()
        guard dataSource != nil else { return }
        var snapshot = dataSource.snapshot()
        guard !snapshot.itemIdentifiers.isEmpty else { return }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func refreshVisibleDownloadState() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let id = dataSource.itemIdentifier(for: indexPath),
                  let cell = collectionView.cellForItem(at: indexPath) as? OwnedAppCell,
                  let app = itemsByID[id] else { continue }
            cell.setDownloading(isDownloading(app))
        }
    }

    private func isDownloading(_ app: OwnedApp) -> Bool {
        UnifiedDownloadManager.shared.downloadRequests.contains { request in
            request.bundleIdentifier == app.bundleID &&
            (request.runtime.status == .waiting ||
             request.runtime.status == .downloading ||
             request.runtime.status == .paused)
        }
    }

    @objc private func handleRefresh() {
        guard let onRefresh else {
            refreshControl.endRefreshing()
            return
        }
        Task { @MainActor in
            await onRefresh()
            self.refreshControl.endRefreshing()
        }
    }
}

extension PurchasedListController: UICollectionViewDelegate {
    // 交互修复：行主体可点，行为与行内下载按钮一致（下载中不响应）
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath),
              let app = itemsByID[id],
              !isDownloading(app) else { return }
        onDownload?(app)
    }
}

extension PurchasedListController: UICollectionViewDataSourcePrefetching {
    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        let urls = indexPaths
            .compactMap { dataSource.itemIdentifier(for: $0) }
            .compactMap { itemsByID[$0]?.iconURL }
        guard !urls.isEmpty else { return }
        IconImageStore.shared.prefetch(
            urls,
            pointSize: OwnedAppCell.iconPointSize,
            cornerRadius: OwnedAppCell.iconCornerRadius
        )
    }
}

struct PurchasedListView: UIViewControllerRepresentable {
    let items: [OwnedApp]
    var onRefresh: (() async -> Void)?
    var onDownload: (OwnedApp) -> Void

    func makeUIViewController(context: Context) -> PurchasedListController {
        let controller = PurchasedListController()
        controller.onRefresh = onRefresh
        controller.onDownload = onDownload
        controller.loadViewIfNeeded()
        controller.apply(items: items)
        return controller
    }

    func updateUIViewController(_ controller: PurchasedListController, context: Context) {
        controller.onRefresh = onRefresh
        controller.onDownload = onDownload
        controller.apply(items: items)
    }
}
