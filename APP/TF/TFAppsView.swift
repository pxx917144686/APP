import SwiftUI
import WebKit
import Foundation

@MainActor
class WebCacheManager: ObservableObject, @unchecked Sendable {
    static let shared = WebCacheManager()
    static let appsURL = URL(string: "https://departures.to/apps")!

    private struct CacheRecord: Codable {
        let url: String
        let html: String
        let etag: String?
        let lastModified: String?
        let storedAt: Date
        let noVarySearchHeader: String?
        let cookieNames: [String]?
        let cookieHash: UInt64?
    }

    private final class ActiveEntry {
        let key: PrefetchKey
        var isHeadersTransaction = false
        var waiters: [CheckedContinuation<String?, Never>] = []

        init(key: PrefetchKey) {
            self.key = key
        }
    }

    private static let cacheVersion = "nik-partition-1"

    private let cacheDirectory: URL
    private let reuseInterval: TimeInterval = 5 * 60
    private let staleReuseInterval: TimeInterval = 30 * 60
    private let noStoreKeys = LRUCache<PrefetchKey, Date>(maxSize: 16)
    private let noVarySearchCache = LRUCache<PrefetchKey, NoVarySearchData>(maxSize: 128)
    private let hostBackoff = BackoffEntryRegistry(policy: .cacheRevalidation)
    private var activeEntries: [PrefetchKey: ActiveEntry] = [:]
    private var doomedKeys: Set<PrefetchKey> = []

    var networkIsolationKey = NetworkIsolationKey(url: WebCacheManager.appsURL)

    private init() {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        cacheDirectory = documentsPath.appendingPathComponent("WebCache")
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        prepareCacheDirectory()
    }

    private func prepareCacheDirectory() {
        let marker = cacheDirectory.appendingPathComponent(".version")
        if let current = try? String(contentsOf: marker, encoding: .utf8),
           current == Self.cacheVersion {
            return
        }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        for file in contents {
            try? FileManager.default.removeItem(at: file)
        }
        try? Self.cacheVersion.write(to: marker, atomically: true, encoding: .utf8)
    }

    private func cacheKey(for url: URL) -> PrefetchKey {
        PrefetchKey(url: url, networkIsolationKey: networkIsolationKey)
    }

    private func fileStem(for key: PrefetchKey) -> String {
        let material = "\(key.networkIsolationKey.cachePartitionKey)|\(key.url.absoluteString)"
        return String(PrefetchCookieListener.hash(material), radix: 16)
    }

    private func cacheFilePath(for key: PrefetchKey) -> URL {
        cacheDirectory.appendingPathComponent("\(fileStem(for: key)).html")
    }

    private func metadataFilePath(for key: PrefetchKey) -> URL {
        cacheDirectory.appendingPathComponent("\(fileStem(for: key)).metadata")
    }

    private func baseURLString(_ url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.fragment = nil
        return components?.string ?? url.absoluteString
    }

    private func header(_ name: String, from headers: [String: String]) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value
    }

    private func readRecord(for key: PrefetchKey) -> CacheRecord? {
        guard let data = try? Data(contentsOf: metadataFilePath(for: key)),
              let record = try? JSONDecoder().decode(CacheRecord.self, from: data) else {
            return nil
        }
        return record
    }

    private func isFresh(_ record: CacheRecord, allowStale: Bool = false) -> Bool {
        let interval = allowStale ? staleReuseInterval : reuseInterval
        return Date().timeIntervalSince(record.storedAt) < interval
    }

    private func cookieIndicesMatch(_ record: CacheRecord, for url: URL) -> Bool {
        guard let names = record.cookieNames, let expected = record.cookieHash else { return true }
        return PrefetchCookieListener.cookieHash(for: names, url: url) == expected
    }

    private func isUsable(_ key: PrefetchKey) -> Bool {
        !doomedKeys.contains(key) && noStoreKeys.peek(key) == nil
    }

    private func equivalentKey(for key: PrefetchKey) -> PrefetchKey? {
        let base = baseURLString(key.url)
        for entry in noVarySearchCache.entriesMostRecentFirst
        where entry.key.networkIsolationKey == key.networkIsolationKey
            && baseURLString(entry.key.url) == base {
            if entry.value.areEquivalent(entry.key.url, key.url) {
                _ = noVarySearchCache.get(entry.key)
                return entry.key
            }
        }
        return nil
    }

    func isCacheValid(for url: URL) -> Bool {
        let key = cacheKey(for: url)
        guard isUsable(key) else { return false }
        if let record = readRecord(for: key),
           isFresh(record, allowStale: true),
           cookieIndicesMatch(record, for: url) {
            return true
        }
        guard let equivalent = equivalentKey(for: key),
              let record = readRecord(for: equivalent),
              isFresh(record, allowStale: true),
              cookieIndicesMatch(record, for: url) else { return false }
        return true
    }

    func getCachedContent(for url: URL) -> String? {
        let key = cacheKey(for: url)
        guard isUsable(key) else { return nil }
        if let record = readRecord(for: key),
           isFresh(record, allowStale: true),
           cookieIndicesMatch(record, for: url) {
            return record.html
        }
        guard let equivalent = equivalentKey(for: key),
              let record = readRecord(for: equivalent),
              isFresh(record, allowStale: true),
              cookieIndicesMatch(record, for: url) else { return nil }
        return record.html
    }

    func getStaleContent(for url: URL) -> String? {
        let key = cacheKey(for: url)
        if let record = readRecord(for: key) { return record.html }
        guard let equivalent = equivalentKey(for: key),
              let record = readRecord(for: equivalent) else { return nil }
        return record.html
    }

    func saveCachedContent(_ content: String, for url: URL) {
        store(content, for: url, headers: [:])
    }

    func store(_ html: String, for url: URL, headers: [String: String]) {
        let key = cacheKey(for: url)
        guard noStoreKeys.peek(key) == nil else { return }
        doomedKeys.remove(key)
        let cookieNames = PrefetchCookieListener.parseCookieIndices(
            header("Cookie-Indices", from: headers),
            vary: header("Vary", from: headers)
        )
        let record = CacheRecord(
            url: url.absoluteString,
            html: html,
            etag: header("ETag", from: headers),
            lastModified: header("Last-Modified", from: headers),
            storedAt: Date(),
            noVarySearchHeader: header("No-Vary-Search", from: headers),
            cookieNames: cookieNames,
            cookieHash: cookieNames.map { PrefetchCookieListener.cookieHash(for: $0, url: url) }
        )
        do {
            try html.write(to: cacheFilePath(for: key), atomically: true, encoding: .utf8)
            try JSONEncoder().encode(record).write(to: metadataFilePath(for: key))
            if let data = NoVarySearchData.parse(record.noVarySearchHeader) {
                noVarySearchCache.put(data, forKey: key)
            } else {
                noVarySearchCache.erase(key)
            }
        } catch {
            doomedKeys.insert(key)
        }
    }

    func doom(for url: URL) {
        let key = cacheKey(for: url)
        doomedKeys.insert(key)
        noVarySearchCache.erase(key)
    }

    func cleanupDoomedEntries() {
        for key in doomedKeys {
            try? FileManager.default.removeItem(at: cacheFilePath(for: key))
            try? FileManager.default.removeItem(at: metadataFilePath(for: key))
        }
        doomedKeys.removeAll()
    }

    private func markNoStore(_ key: PrefetchKey) {
        noStoreKeys.put(Date(), forKey: key)
        doomedKeys.insert(key)
        noVarySearchCache.erase(key)
    }

    func loadHTML(for url: URL) async -> String? {
        if let hit = getCachedContent(for: url) { return hit }
        let key = cacheKey(for: url)
        if noStoreKeys.peek(key) != nil { return nil }

        if let entry = activeEntries[key] {
            return await withCheckedContinuation { continuation in
                entry.waiters.append(continuation)
            }
        }

        let entry = ActiveEntry(key: key)
        entry.isHeadersTransaction = true
        activeEntries[key] = entry
        let record = readRecord(for: key)
        let result = await fetch(url, revalidating: record)
        entry.isHeadersTransaction = false
        activeEntries[key] = nil
        let waiters = entry.waiters
        entry.waiters.removeAll()
        for waiter in waiters {
            waiter.resume(returning: result)
        }
        return result
    }

    func reloadHTML(for url: URL) async -> String? {
        let key = cacheKey(for: url)
        doomedKeys.remove(key)
        noVarySearchCache.erase(key)
        return await fetch(url, revalidating: nil)
    }

    private func fetch(_ url: URL, revalidating record: CacheRecord?) async -> String? {
        let host = url.host ?? url.absoluteString
        if hostBackoff.shouldRejectRequest(for: host) {
            return getStaleContent(for: url)
        }
        var request = URLRequest(url: url)
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringCacheData
        if let record {
            if let etag = record.etag {
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            }
            if let lastModified = record.lastModified {
                request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
            }
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                hostBackoff.informResult(for: host, succeeded: false)
                return nil
            }
            let headers = http.allHeaderFields.reduce(into: [String: String]()) { result, item in
                result[String(describing: item.key)] = String(describing: item.value)
            }
            if http.statusCode == 304 {
                hostBackoff.informResult(for: host, succeeded: true)
                if let record {
                    let refreshed = CacheRecord(
                        url: record.url,
                        html: record.html,
                        etag: record.etag,
                        lastModified: record.lastModified,
                        storedAt: Date(),
                        noVarySearchHeader: record.noVarySearchHeader,
                        cookieNames: record.cookieNames,
                        cookieHash: record.cookieHash
                    )
                    try? JSONEncoder().encode(refreshed).write(to: metadataFilePath(for: cacheKey(for: url)))
                }
                return record?.html
            }
            guard (200...299).contains(http.statusCode) else {
                if http.statusCode >= 500 {
                    hostBackoff.informResult(for: host, succeeded: false)
                }
                return nil
            }
            hostBackoff.informResult(for: host, succeeded: true)
            let cacheControl = header("Cache-Control", from: headers)?.lowercased() ?? ""
            if cacheControl.contains("no-store") {
                markNoStore(cacheKey(for: url))
                return nil
            }
            guard let html = String(data: data, encoding: .utf8) else { return nil }
            store(html, for: http.url ?? url, headers: headers)
            return html
        } catch {
            hostBackoff.informResult(for: host, succeeded: false)
            return getStaleContent(for: url)
        }
    }
}

func isAdUrl(_ urlString: String) -> Bool {
    let adDomains = [
        "googleads.g.doubleclick.net",
        "googlesyndication.com",
        "doubleclick.net",
        "amazon-adsystem.com",
        "facebook.com/tr",
        "connect.facebook.net/tr",
        "twitter.com/i/adsct",
        "ads-twitter.com",
        "baidu.com/afp",
        "cpro.baidu.com",
        "sogou.com/ads",
        "ads.sogou.com",
        "googletagmanager.com/gtag/js",
        "googletagservices.com",
        "google-analytics.com/analytics.js",
        "analytics.google.com",
        "adnxs.com",
        "adsrvr.org"
    ]
    return adDomains.contains { urlString.lowercased().contains($0.lowercased()) }
}

@MainActor
struct TFAppsView: View {
    @Binding var webState: WebState?
    var reloadToken: Int = 0
    @StateObject private var viewModel = WebStateViewModel()
    @State private var hasCachedContent = false
    @Environment(ThemeManager.self) private var themeManager
    private let url = WebCacheManager.appsURL

    var body: some View {
        ZStack {
            if let errorMessage = viewModel.errorMessage {
                VStack(spacing: 20) {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 50))
                        .foregroundColor(.orange)
                    Text("load_failed".localized)
                        .font(.app(.title2))
                        .fontWeight(.semibold)
                    Text(errorMessage)
                        .font(.app(.body))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button("retry".localized) {
                        viewModel.errorMessage = nil
                        webState?.reload()
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
            } else {
                WebStateView(webState: webState)
                    .ignoresSafeArea(.all, edges: .all)
                    .overlay(
                        Group {
                            if viewModel.isLoading && !hasCachedContent {
                                VStack {
                                    ProgressView()
                                        .scaleEffect(1.5)
                                    Text("loading".localized)
                                        .font(.app(.headline))
                                        .padding(.top, 16)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(themeManager.backgroundPrimary.opacity(0.9))
                            }
                        }
                    )
            }
        }
        .onAppear {
            guard webState == nil else {
                if let webState { viewModel.attach(webState) }
                return
            }
            let state = BrowserState.shared.createWebState(for: url)
            state.delegate = WebCacheCoordinator.shared
            state.addObserver(WebCacheCoordinator.shared)
            viewModel.attach(state)
            hasCachedContent = BrowserState.shared.cache.isCacheValid(for: url)
            BrowserState.shared.prewarm(url)
            webState = state
            loadInitialContent(into: state)
        }
        .onChange(of: reloadToken) { 
            hardReload()
        }
        .onDisappear {
            guard let webState else { return }
            viewModel.detach()
            webState.removeObserver(WebCacheCoordinator.shared)
            BrowserState.shared.releaseWebState(webState, cacheForReuse: true)
            self.webState = nil
        }
    }

    private func hardReload() {
        guard let webState else { return }
        Task { @MainActor in
            if let html = await BrowserState.shared.cache.reloadHTML(for: url) {
                hasCachedContent = true
                webState.loadHTML(html, baseURL: url)
            } else {
                var request = URLRequest(url: url)
                request.setValue(
                    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                    forHTTPHeaderField: "User-Agent"
                )
                request.timeoutInterval = 30
                request.cachePolicy = .reloadIgnoringCacheData
                webState.load(request)
            }
        }
    }

    private func loadInitialContent(into state: WebState) {
        if state.contentIsReady {
            hasCachedContent = true
            return
        }
        Task { @MainActor in
            if let prefetched = await PrefetchService.shared.resolve(url) {
                BrowserState.shared.cache.saveCachedContent(prefetched, for: url)
                hasCachedContent = true
                state.loadHTML(prefetched, baseURL: url)
                return
            }
            if let cached = BrowserState.shared.cache.getCachedContent(for: url) {
                hasCachedContent = true
                state.loadHTML(cached, baseURL: url)
                return
            }
            if let html = await BrowserState.shared.cache.loadHTML(for: url) {
                hasCachedContent = true
                state.loadHTML(html, baseURL: url)
            } else {
                var request = URLRequest(url: url)
                request.setValue(
                    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                    forHTTPHeaderField: "User-Agent"
                )
                request.timeoutInterval = 30
                state.load(request)
            }
        }
    }
}

@MainActor
final class WebCacheCoordinator: WebStateDelegate, WebStateObserver {
    static let shared = WebCacheCoordinator()

    private init() {}

    func webState(_ webState: WebState, didFinishNavigationTo url: URL?, html: String?) {
        guard let url, let html else { return }
        BrowserState.shared.cache.saveCachedContent(html, for: url)
    }

    func webStateDidStartLoading(_ webState: WebState) {
        PrefetchService.shared.cancelUnrelatedPrefetchForNavigation()
    }

    func webState(_ webState: WebState, didFailNavigation error: Error) {
        PrefetchService.shared.cancelUnrelatedPrefetchForNavigation()
    }

    func webStateWebProcessDidTerminate(_ webState: WebState) {
        PrefetchService.shared.cancelUnrelatedPrefetchForNavigation()
    }
}

struct WebStateView: UIViewRepresentable {
    let webState: WebState?

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = UIColor.systemBackground
        attach(in: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        attach(in: container)
    }

    private func attach(in container: UIView) {
        guard let webView = webState?.webView else { return }
        guard webView.superview !== container else { return }
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)
        forceRepaint(webView)
    }

    /// 重新挂载的 WebView（BackForwardCache 复用/离屏预渲染）带着旧的坏瓦片，
    /// 图片区域是空白，要用户滚动几次才逐块重绘。挂载后轻推一次 scroll offset，
    /// 触发 WebKit 对可视区域立即重新光栅化。
    private func forceRepaint(_ webView: WKWebView, attempt: Int = 0) {
        DispatchQueue.main.async { [weak webView] in
            guard let webView, webView.superview != nil else { return }
            if webView.bounds.width < 1 || webView.bounds.height < 1 {
                if attempt < 5 { self.forceRepaint(webView, attempt: attempt + 1) }
                return
            }
            webView.setNeedsLayout()
            webView.layoutIfNeeded()
            let scrollView = webView.scrollView
            let offset = scrollView.contentOffset
            var nudged = offset
            nudged.y += 0.5
            scrollView.setContentOffset(nudged, animated: false)
            scrollView.setContentOffset(offset, animated: false)
        }
    }
}

@MainActor
struct TFAppsWebSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themeManager
    @State private var webState: WebState?
    @State private var reloadToken = 0

    var body: some View {
        NavigationStack {
            TFAppsView(webState: $webState, reloadToken: reloadToken)
                .navigationTitle("TestFlight Apps")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            SoundEffects.play(.tap)
                            reloadToken += 1
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16, weight: .semibold))
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("done".localized) {
                            SoundEffects.play(.tap)
                            dismiss()
                        }
                    }
                }
        }
        .tint(themeManager.accentColor)
        .swipeDownToDismiss {
            SoundEffects.play(.tap)
            dismiss()
        }
    }
}
