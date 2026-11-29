import Foundation

struct NavigationItem: Identifiable, Equatable {
    let id: UUID
    var url: URL
    var title: String?
    var timestamp: Date
    var isRendered: Bool

    init(url: URL, title: String? = nil, isRendered: Bool = false) {
        self.id = UUID()
        self.url = url
        self.title = title
        self.timestamp = Date()
        self.isRendered = isRendered
    }
}

enum NavigationReloadType {
    case normal
    case bypassingCache
    case bypassingProxyAndCache
}

@MainActor
final class NavigationManager {
    private(set) var items: [NavigationItem] = []
    private(set) var pendingItem: NavigationItem?
    private(set) var currentIndex = -1
    private(set) var reloadType: NavigationReloadType = .normal

    var visibleItem: NavigationItem? {
        guard items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    var canGoBack: Bool {
        currentIndex > 0
    }

    var canGoForward: Bool {
        currentIndex >= 0 && currentIndex < items.count - 1
    }

    var backItemList: [NavigationItem] {
        guard currentIndex > 0 else { return [] }
        return Array(items[0..<currentIndex].reversed())
    }

    var forwardItemList: [NavigationItem] {
        guard currentIndex >= 0, currentIndex < items.count - 1 else { return [] }
        return Array(items[(currentIndex + 1)...])
    }

    var itemCount: Int { items.count }

    func addPendingItem(url: URL) {
        pendingItem = NavigationItem(url: url)
    }

    func commitPendingItem(title: String? = nil) {
        guard var item = pendingItem else { return }
        pendingItem = nil
        item.title = title ?? item.title
        item.isRendered = true
        item.timestamp = Date()
        if currentIndex >= 0, currentIndex < items.count - 1 {
            items.removeSubrange((currentIndex + 1)...)
        }
        items.append(item)
        currentIndex = items.count - 1
    }

    func discardPendingItem() {
        pendingItem = nil
    }

    func updateVisibleItem(title: String? = nil, url: URL? = nil) {
        guard items.indices.contains(currentIndex) else { return }
        if let title { items[currentIndex].title = title }
        if let url { items[currentIndex].url = url }
    }

    func updateTitle(_ title: String?, for url: URL) {
        guard let index = items.lastIndex(where: { $0.url.absoluteString == url.absoluteString }) else { return }
        items[index].title = title
    }

    func goBack() -> URL? {
        guard canGoBack else { return nil }
        currentIndex -= 1
        reloadType = .normal
        return visibleItem?.url
    }

    func goForward() -> URL? {
        guard canGoForward else { return nil }
        currentIndex += 1
        reloadType = .normal
        return visibleItem?.url
    }

    func reload(bypassingCache: Bool) -> URL? {
        reloadType = bypassingCache ? .bypassingCache : .normal
        return visibleItem?.url
    }

    func clear() {
        items.removeAll()
        pendingItem = nil
        currentIndex = -1
        reloadType = .normal
    }
}
