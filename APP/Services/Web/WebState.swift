import Foundation
import UIKit
import WebKit

@MainActor
protocol WebStateObserver: AnyObject {
    func webStateDidStartLoading(_ webState: WebState)
    func webStateDidFinishNavigation(_ webState: WebState)
    func webState(_ webState: WebState, didFailNavigation error: Error)
    func webStateDidChangeProgress(_ webState: WebState, progress: Double)
    func webState(_ webState: WebState, didUpdateTitle title: String?)
    func webState(_ webState: WebState, didUpdateURL url: URL?)
    func webStateWebProcessDidTerminate(_ webState: WebState)
}

extension WebStateObserver {
    func webStateDidStartLoading(_ webState: WebState) {}
    func webStateDidFinishNavigation(_ webState: WebState) {}
    func webState(_ webState: WebState, didFailNavigation error: Error) {}
    func webStateDidChangeProgress(_ webState: WebState, progress: Double) {}
    func webState(_ webState: WebState, didUpdateTitle title: String?) {}
    func webState(_ webState: WebState, didUpdateURL url: URL?) {}
    func webStateWebProcessDidTerminate(_ webState: WebState) {}
}

@MainActor
protocol WebStateDelegate: AnyObject {
    func webState(_ webState: WebState, shouldStartLoadWith request: URLRequest, navigationType: WKNavigationType) -> Bool
    func webState(_ webState: WebState, didFinishNavigationTo url: URL?, html: String?)
    func webState(_ webState: WebState, didCommitNavigationTo url: URL?)
}

extension WebStateDelegate {
    func webState(_ webState: WebState, shouldStartLoadWith request: URLRequest, navigationType: WKNavigationType) -> Bool {
        true
    }
    func webState(_ webState: WebState, didFinishNavigationTo url: URL?, html: String?) {}
    func webState(_ webState: WebState, didCommitNavigationTo url: URL?) {}
}

private final class WeakWebStateObserver {
    weak var value: WebStateObserver?
    init(_ value: WebStateObserver) {
        self.value = value
    }
}

enum AdBlockController {
    static let messageHandlerName = "adBlocker"
    static let script = """
    (function() {
        const adSelectors = [
            '.ads', '.advertisement', '.ad-banner', '.ad-container', '.ad-wrapper',
            '.advertisement-container', '.banner-ad', '.popup-ad', '.modal-ad',
            '.sidebar-ad', '.header-ad', '.footer-ad', '.google-ads', '.google-ad',
            '.doubleclick', '.amazon-ads', '.facebook-ad', '.twitter-ad',
            '[data-ad]', '[data-advertisement]', '[data-banner]',
            '.fb-ad', '.twitter-ad', '.instagram-ad',
            '.video-ad', '.pre-roll-ad', '.mid-roll-ad', '.post-roll-ad'
        ];

        function isImportantElement(element) {
            const importantSelectors = [
                'nav', 'header', 'footer', 'main', 'section', 'article',
                '.navigation', '.header', '.footer', '.main', '.content',
                '.menu', '.sidebar', '.toolbar', '.button', '.link',
                'button', 'a', 'input', 'select', 'textarea'
            ];
            return importantSelectors.some(selector => element.matches && element.matches(selector));
        }

        function removeAds() {
            adSelectors.forEach(selector => {
                try {
                    const elements = document.querySelectorAll(selector);
                    elements.forEach(element => {
                        const text = element.textContent || '';
                        const adKeywords = [
                            'advertisement', 'sponsored', 'promotion',
                            'click here', 'download now', 'install now',
                            'banner ad', 'popup ad', 'modal ad'
                        ];
                        const lowerText = text.toLowerCase();
                        const hasAdText = adKeywords.some(keyword => lowerText.includes(keyword));
                        if (hasAdText && !isImportantElement(element)) {
                            element.style.display = 'none';
                            element.remove();
                            window.webkit.messageHandlers.adBlocker.postMessage({ type: 'ad_blocked' });
                        }
                    });
                } catch (e) {}
            });
        }

        setTimeout(() => {
            removeAds();
            const observer = new MutationObserver(() => setTimeout(removeAds, 100));
            observer.observe(document.body, { childList: true, subtree: true });
        }, 1000);
    })();
    """
}

@MainActor
final class WebState: NSObject {
    let webView: WKWebView
    let navigationManager = NavigationManager()
    weak var delegate: WebStateDelegate?

    private var observers: [WeakWebStateObserver] = []
    private(set) var adBlockCount = 0
    private(set) var isLoading = false
    private(set) var lastError: Error?
    private(set) var title: String?
    private(set) var url: URL?
    private(set) var estimatedProgress: Double = 0
    private(set) var lastCommittedURL: URL?
    private(set) var lastFailureWasProvisional = false
    private var webProcessTerminationRestarts = 0
    private var progressObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?
    private var titleObservation: NSKeyValueObservation?

    private(set) var contentIsReady: Bool

    var canGoBack: Bool { webView.canGoBack }
    var canGoForward: Bool { webView.canGoForward }

    init(webView: WKWebView, contentIsReady: Bool = false) {
        self.webView = webView
        self.contentIsReady = contentIsReady
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor.systemBackground
        webView.isHidden = false
        webView.configuration.userContentController.removeScriptMessageHandler(forName: AdBlockController.messageHandlerName)
        webView.configuration.userContentController.add(self, name: AdBlockController.messageHandlerName)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: TFIconFallback.handlerName)
        webView.configuration.userContentController.add(TFIconFallback.shared, name: TFIconFallback.handlerName)
        TFIconFallback.shared.attach(to: webView)
        url = webView.url
        title = webView.title
        startObserving()
    }

    deinit {
        progressObservation?.invalidate()
        urlObservation?.invalidate()
        titleObservation?.invalidate()
    }

    func addObserver(_ observer: WebStateObserver) {
        observers.removeAll { $0.value == nil }
        guard !observers.contains(where: { $0.value === observer }) else { return }
        observers.append(WeakWebStateObserver(observer))
    }

    func removeObserver(_ observer: WebStateObserver) {
        observers.removeAll { $0.value == nil || $0.value === observer }
    }

    func load(_ request: URLRequest) {
        lastError = nil
        navigationManager.addPendingItem(url: request.url ?? webView.url ?? URL(string: "about:blank")!)
        webView.load(request)
    }

    func load(_ url: URL) {
        load(URLRequest(url: url))
    }

    func loadHTML(_ html: String, baseURL: URL) {
        lastError = nil
        navigationManager.addPendingItem(url: baseURL)
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    func reload() {
        lastError = nil
        if let target = navigationManager.reload(bypassingCache: false) {
            navigationManager.addPendingItem(url: target)
        }
        webView.reload()
    }

    func reloadFromOrigin() {
        lastError = nil
        if let target = navigationManager.reload(bypassingCache: true) {
            navigationManager.addPendingItem(url: target)
        }
        webView.reloadFromOrigin()
    }

    func stopLoading() {
        webView.stopLoading()
    }

    func goBack() {
        guard webView.canGoBack else { return }
        _ = navigationManager.goBack()
        webView.goBack()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        _ = navigationManager.goForward()
        webView.goForward()
    }

    func detach() {
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: AdBlockController.messageHandlerName)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: TFIconFallback.handlerName)
    }

    private func startObserving() {
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in
                self?.estimatedProgress = value
                self?.notifyProgress(value)
            }
        }
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, change in
            let value = change.newValue ?? nil
            Task { @MainActor in
                self?.url = value
                self?.notifyURL(value)
            }
        }
        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] _, change in
            let value = change.newValue ?? nil
            Task { @MainActor in
                self?.title = value
                self?.notifyTitle(value)
            }
        }
    }

    private func notifyStartLoading() {
        observers.compactMap(\.value).forEach { $0.webStateDidStartLoading(self) }
    }

    private func notifyFinish() {
        observers.compactMap(\.value).forEach { $0.webStateDidFinishNavigation(self) }
    }

    private func notifyFailure(_ error: Error) {
        observers.compactMap(\.value).forEach { $0.webState(self, didFailNavigation: error) }
    }

    private func notifyProgress(_ progress: Double) {
        observers.compactMap(\.value).forEach { $0.webStateDidChangeProgress(self, progress: progress) }
    }

    private func notifyTitle(_ title: String?) {
        observers.compactMap(\.value).forEach { $0.webState(self, didUpdateTitle: title) }
    }

    private func notifyURL(_ url: URL?) {
        observers.compactMap(\.value).forEach { $0.webState(self, didUpdateURL: url) }
    }

    private func notifyWebProcessTerminated() {
        observers.compactMap(\.value).forEach { $0.webStateWebProcessDidTerminate(self) }
    }
}

extension WebState: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        notifyStartLoading()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        let committed = webView.url
        lastCommittedURL = committed
        if let committed {
            navigationManager.updateVisibleItem(url: committed)
        }
        delegate?.webState(self, didCommitNavigationTo: committed)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        lastError = nil
        webProcessTerminationRestarts = 0
        let finishedURL = webView.url
        navigationManager.commitPendingItem(title: webView.title)
        notifyFinish()
        delegate?.webState(self, didFinishNavigationTo: finishedURL, html: nil)
        webView.evaluateJavaScript("document.documentElement.outerHTML") { [weak self] result, _ in
            guard let self, let html = result as? String else { return }
            Task { @MainActor in
                self.delegate?.webState(self, didFinishNavigationTo: finishedURL, html: html)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleFailure(error, isProvisional: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleFailure(error, isProvisional: true)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        notifyWebProcessTerminated()
        // A page that keeps killing the renderer would otherwise reload forever,
        // amplifying the very memory pressure that caused the kill.
        guard webProcessTerminationRestarts < 3 else { return }
        webProcessTerminationRestarts += 1
        webView.reload()
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let request = navigationAction.request
        if let rawURL = request.url?.absoluteString, isAdUrl(rawURL) {
            adBlockCount += 1
            decisionHandler(.cancel)
            return
        }
        let allowed = delegate?.webState(self, shouldStartLoadWith: request, navigationType: navigationAction.navigationType) ?? true
        decisionHandler(allowed ? .allow : .cancel)
    }

    private func handleFailure(_ error: Error, isProvisional: Bool) {
        isLoading = false
        lastError = error
        lastFailureWasProvisional = isProvisional
        navigationManager.discardPendingItem()
        notifyFailure(error)
    }
}

extension WebState: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == AdBlockController.messageHandlerName else { return }
        adBlockCount += 1
    }
}
