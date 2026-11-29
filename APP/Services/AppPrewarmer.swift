import Foundation
import Nuke

@MainActor
enum AppPrewarmer {
    private static var warmed = false
    private static let prefetcher = ImagePrefetcher(destination: .diskCache, maxConcurrentRequestCount: 3)

    static func warm() {
        guard !warmed else { return }
        warmed = true

        _ = ThemeManager.shared
        _ = AppStore.this
        _ = SigningStore.shared
        _ = SigningHistoryStore.shared

        let downloads = UnifiedDownloadManager.shared
        let iconURLs = downloads.downloadRequests.compactMap { request -> URL? in
            guard let raw = request.package.iconURL else { return nil }
            return URL(string: raw)
        }
        prefetcher.startPrefetching(with: Array(iconURLs.prefix(24)))
        PrefetchService.shared.prefetchWithSpeculationRules(
            [WebCacheManager.appsURL],
            predictor: .embedder,
            plannedMaxPreloadingType: .kPrefetch,
            networkIsolationKey: WebCacheManager.shared.networkIsolationKey
        )
        PreconnectManager.shared.maybePreconnect(
            WebCacheManager.appsURL,
            networkIsolationKey: WebCacheManager.shared.networkIsolationKey
        )
        for iconURL in iconURLs.prefix(4) {
            DNSWarmer.warm(iconURL)
        }
    }
}
