import Foundation
import UIKit
import WebKit

@MainActor
enum WebViewFactory {
    /// 离屏创建的 WebView（预渲染/预热）必须用真实屏幕尺寸，不能用 .zero：
    /// WebKit 会按 0×0 视口排版和光栅化，挂载显示后坏瓦片不会自动重绘，
    /// 页面图片要用户滚动几次才逐步出现。
    static func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let frame = scenes.first?.screen.bounds ?? UIScreen.main.bounds
        return WKWebView(frame: frame, configuration: configuration)
    }
}

@MainActor
final class BrowserState {
    static let shared = BrowserState()

    let cache = WebCacheManager.shared
    let prefetch = PrefetchService.shared
    let preconnect = PreconnectManager.shared
    let backForwardCache = BackForwardCache.shared
    let prerender = PrerenderManager.shared
    let decider = PreloadingDecider.shared

    private(set) weak var activeWebState: WebState?
    private var prewarmedWebViews: [WKWebView] = []
    private let prewarmPoolLimit = 2

    var networkIsolationKey: NetworkIsolationKey { cache.networkIsolationKey }

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.discardPrewarmedWebViews() }
        }
    }

    func prewarmWebView() {
        guard prewarmedWebViews.count < prewarmPoolLimit else { return }
        let webView = WebViewFactory.makeWebView(configuration: makeWebViewConfiguration())
        prewarmedWebViews.append(webView)
    }

    func discardPrewarmedWebViews() {
        prewarmedWebViews.removeAll()
    }

    func makeWebViewConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: AdBlockController.script,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: TFIconFallback.script,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        return configuration
    }

    func createWebState(for url: URL) -> WebState {
        let state: WebState
        if let prepared = prerender.takeReadyWebView(for: url) {
            state = WebState(webView: prepared, contentIsReady: true)
        } else if let restored = backForwardCache.take(for: url) {
            state = WebState(webView: restored.webView, contentIsReady: true)
        } else if let prewarmed = prewarmedWebViews.popLast() {
            state = WebState(webView: prewarmed)
        } else {
            state = WebState(webView: WebViewFactory.makeWebView(configuration: makeWebViewConfiguration()))
        }
        if prewarmedWebViews.isEmpty { prewarmWebView() }
        activeWebState = state
        return state
    }

    func releaseWebState(_ webState: WebState, cacheForReuse: Bool) {
        webState.detach()
        if cacheForReuse, let url = webState.url, !webState.isLoading {
            _ = backForwardCache.store(webState.webView, url: url, title: webState.title)
        }
        if activeWebState === webState {
            activeWebState = nil
        }
    }

    func prewarm(_ url: URL) {
        preconnect.maybePreconnect(url, networkIsolationKey: networkIsolationKey)
        prefetch.bumpPriorityAheadOfImminentNavigation(for: url)
        prefetch.prefetchWithSpeculationRules(
            [url],
            predictor: .viewportHeuristic,
            plannedMaxPreloadingType: .kPrerender,
            networkIsolationKey: networkIsolationKey
        )
    }

    func startPrerender(for url: URL, html: String?, eagerness: SpeculationEagerness) {
        prerender.startPrerender(
            url: url,
            html: html,
            eagerness: eagerness,
            configuration: makeWebViewConfiguration()
        )
    }
}
