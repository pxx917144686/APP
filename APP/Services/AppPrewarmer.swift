import Foundation
import Nuke

@MainActor
enum AppPrewarmer {
    private static var warmed = false
    private static let prefetcher = ImagePrefetcher(destination: .diskCache, maxConcurrentRequestCount: 3)

    private static let preconnectOrigins: [URL] = [
        URL(string: "https://itunes.apple.com")!,
        URL(string: "https://buy.itunes.apple.com")!,
        URL(string: "https://apps.apple.com")!,
        WebCacheManager.appsURL
    ]

    private static let dnsWarmHosts: [String] = [
        "itunes.apple.com",
        "buy.itunes.apple.com",
        "apps.apple.com",
        "testflight.apple.com",
        "departures.to"
    ]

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
        for origin in Self.preconnectOrigins {
            PreconnectManager.shared.maybePreconnect(
                origin,
                networkIsolationKey: NetworkIsolationKey(url: origin)
            )
        }
        for host in Self.dnsWarmHosts {
            DNSWarmer.warm(host: host)
        }
        for iconURL in iconURLs.prefix(6) {
            DNSWarmer.warm(iconURL)
        }
        BrowserState.shared.prewarmWebView()
        warmKBSync()
    }

    private static func warmKBSync() {
        Task { @MainActor in
            guard let account = AppStore.this.selectedAccount else { return }
            let guid = GUIDCache.shared.get()
            guard !guid.isEmpty, UInt64(account.dsPersonId) != nil else { return }
            _ = try? await SAPSigner.shared.kbsync(guid: guid, dsid: account.dsPersonId, useCache: true)
        }
    }
}
