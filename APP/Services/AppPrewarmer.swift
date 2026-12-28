import Foundation
import SwiftUI
import Nuke

@MainActor
enum AppPrewarmer {
    private static var warmed = false
    private static var accountsObserver: NSObjectProtocol?
    private static let prefetcher = ImagePrefetcher(destination: .diskCache, maxConcurrentRequestCount: 3)

    private static let preconnectOrigins: [URL] = [
        URL(string: "https://itunes.apple.com")!,
        URL(string: "https://buy.itunes.apple.com")!,
        URL(string: "https://apps.apple.com")!,
        URL(string: "https://testflight.apple.com")!,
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            BrowserState.shared.prewarmWebView()
        }
        if let account = AppStore.this.selectedAccount {
            runAccountWarmup(account: account)
        } else {
            observeAccountsLoaded()
        }
        prewarmVisualCaches()
    }

    private static func observeAccountsLoaded() {
        accountsObserver = NotificationCenter.default.addObserver(
            forName: .appAccountsDidLoad, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                if let token = accountsObserver {
                    NotificationCenter.default.removeObserver(token)
                    accountsObserver = nil
                }
                guard let account = AppStore.this.selectedAccount else { return }
                runAccountWarmup(account: account)
            }
        }
    }

    private static func runAccountWarmup(account: Account) {
        warmPurchasedIcons(account: account)
        warmKBSync(account: account)
    }

    private static var visualPrewarmTask: Task<Void, Never>?

    static func scheduleVisualCachePrewarm() {
        visualPrewarmTask?.cancel()
        visualPrewarmTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled else { return }
            prewarmCurrentVisualCaches()
        }
    }

    private static func prewarmCurrentVisualCaches() {
        let tm = ThemeManager.shared
        let accent = UIColor(tm.accentColor)
        let style = tm.glassStyle
        let preset = tm.activePreset
        let customBackground = tm.useCustomBackground
        let customBackgroundColor = tm.customBackgroundColor
        let useCustomSurface = tm.useCustomSurface
        let surface = tm.surfacePrimary
        let cardOpacity = tm.presetCardOpacity
        Task.detached(priority: .utility) {
            for dark in [false, true] {
                let backdrop = preset?.backdrop(isDark: dark)
                let base: UIColor
                if customBackground, let backdrop {
                    base = UIColor(Color(hex: backdrop.mid))
                } else if customBackground {
                    base = UIColor(customBackgroundColor)
                } else {
                    base = dark ? UIColor(AppPalette.darkBackground) : UIColor(AppPalette.lightBackground)
                }
                _ = BackdropImageCache.shared.image(
                    base: base, accent: accent, dark: dark, style: style, backdrop: backdrop
                )

                let shade = dark ? UIColor.black : UIColor(Color(hex: "#24404F"))
                let top: UIColor
                let bottom: UIColor
                if useCustomSurface || customBackground {
                    let alpha = cardOpacity ?? (style != nil ? 0.42 : 0.55)
                    let baseColor = UIColor(surface)
                    top = baseColor.withAlphaComponent(alpha)
                    bottom = baseColor.withAlphaComponent(alpha * 0.72)
                } else {
                    let card = dark ? UIColor(AppPalette.darkCard) : UIColor(AppPalette.lightCard)
                    top = card.withAlphaComponent(dark ? 0.40 : 0.52)
                    bottom = card.withAlphaComponent(dark ? 0.26 : 0.36)
                }
                _ = GlossBackgroundCache.shared.image(top: top, bottom: bottom, shade: shade, dark: dark)
            }
        }
    }

    private static func prewarmVisualCaches() {
        let accent = UIColor(ThemeManager.shared.accentColor)
        let lightBase = UIColor(AppPalette.lightBackground)
        let darkBase = UIColor(AppPalette.darkBackground)
        let darkCard = UIColor(AppPalette.darkCard)
        let lightCard = UIColor(AppPalette.lightCard)
        let shadeDark = UIColor.black
        let shadeLight = UIColor(Color(hex: "#24404F"))
        Task.detached(priority: .utility) {
            for dark in [false, true] {
                let base = dark ? darkBase : lightBase
                _ = BackdropImageCache.shared.image(
                    base: base, accent: accent, dark: dark, style: nil, backdrop: nil
                )
                let card = dark ? darkCard : lightCard
                let shade = dark ? shadeDark : shadeLight
                let top = card.withAlphaComponent(dark ? 0.40 : 0.52)
                let bottom = card.withAlphaComponent(dark ? 0.26 : 0.36)
                _ = GlossBackgroundCache.shared.image(top: top, bottom: bottom, shade: shade, dark: dark)
            }
        }
        scheduleVisualCachePrewarm()
    }

    private static func warmPurchasedIcons(account: Account) {
        let key = account.dsPersonId
        Task.detached(priority: .utility) {
            _ = PurchasedIconCache.shared
            guard let list = PurchasedListCache.shared.list(for: key), !list.isEmpty else { return }
            let urls = list.prefix(24).compactMap(\.iconURL)
            guard !urls.isEmpty else { return }
            await IconImageStore.shared.prefetch(
                urls,
                pointSize: OwnedAppCell.iconPointSize,
                cornerRadius: OwnedAppCell.iconCornerRadius
            )
        }
    }

    private static func warmKBSync(account: Account) {
        Task { @MainActor in
            let guid = GUIDCache.shared.get()
            guard !guid.isEmpty, UInt64(account.dsPersonId) != nil else { return }
            _ = try? await SAPSigner.shared.kbsync(guid: guid, dsid: account.dsPersonId, useCache: true)
        }
    }
}
