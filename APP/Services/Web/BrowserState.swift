import Foundation
import UIKit
import WebKit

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

    var networkIsolationKey: NetworkIsolationKey { cache.networkIsolationKey }

    private init() {}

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
        let webView: WKWebView
        if let prepared = prerender.takeReadyWebView(for: url) {
            webView = prepared
        } else if let restored = backForwardCache.take(for: url) {
            webView = restored.webView
        } else {
            webView = WKWebView(frame: .zero, configuration: makeWebViewConfiguration())
        }
        let state = WebState(webView: webView)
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
