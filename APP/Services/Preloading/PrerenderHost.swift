import Foundation
import WebKit

@MainActor
final class PrerenderHost {
    enum LifecycleState: String {
        case inactive
        case creating
        case running
        case readyForActivation
        case activated
    }

    enum CancellationReason: String {
        case tooLongToBeHidden
        case memoryPressureOnTrigger
        case memoryPressureAfterTriggered
        case triggerBackgrounded
        case crossSiteNavigationInInitialNavigation
        case inProgressNavigation
        case navigationRequestNetworkError
        case activationNavigationParameterMismatch
        case speculationRuleRemoved
        case navigationMismatch
        case userTriggeredNavigation
        case rendererProcessTerminated
        case disabledByConfiguration
    }

    let id = UUID()
    let url: URL
    let eagerness: SpeculationEagerness
    let createdAt = Date()
    private(set) var state: LifecycleState = .inactive
    private(set) var cancellationReason: CancellationReason?
    private(set) var becameReadyAt: Date?
    private(set) var webView: WKWebView?

    var onStateChange: ((PrerenderHost) -> Void)?
    var onCancel: ((PrerenderHost, CancellationReason) -> Void)?

    init(url: URL, eagerness: SpeculationEagerness) {
        self.url = url
        self.eagerness = eagerness
    }

    var isReady: Bool {
        state == .readyForActivation
    }

    var isActivatable: Bool {
        state == .readyForActivation && webView != nil
    }

    func start(
        html: String?,
        timeout: TimeInterval,
        delegate: WKNavigationDelegate?,
        configuration: WKWebViewConfiguration? = nil
    ) {
        guard state == .inactive else { return }
        state = .creating
        onStateChange?(self)

        let resolvedConfiguration = configuration ?? WKWebViewConfiguration()
        resolvedConfiguration.allowsInlineMediaPlayback = true
        resolvedConfiguration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WebViewFactory.makeWebView(configuration: resolvedConfiguration)
        webView.isHidden = true
        webView.navigationDelegate = delegate
        if let html {
            webView.loadHTMLString(html, baseURL: url)
        } else {
            webView.load(URLRequest(url: url))
        }
        self.webView = webView
        state = .running
        onStateChange?(self)

        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self, self.state == .running || self.state == .creating else { return }
            self.cancel(.tooLongToBeHidden)
        }
    }

    func markReady() {
        guard state == .running || state == .creating else { return }
        state = .readyForActivation
        becameReadyAt = Date()
        onStateChange?(self)
    }

    func activate(expectedURL: URL) -> WKWebView? {
        guard state == .readyForActivation, let webView else {
            cancel(.activationNavigationParameterMismatch)
            return nil
        }
        guard matches(expectedURL) else {
            cancel(.activationNavigationParameterMismatch)
            return nil
        }
        state = .activated
        onStateChange?(self)
        self.webView = nil
        return webView
    }

    func matches(_ candidate: URL) -> Bool {
        if candidate.absoluteString == url.absoluteString { return true }
        guard var lhs = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var rhs = URLComponents(url: candidate, resolvingAgainstBaseURL: false) else { return false }
        lhs.fragment = nil
        rhs.fragment = nil
        return lhs.string == rhs.string
    }

    func cancel(_ reason: CancellationReason) {
        guard state != .activated, cancellationReason == nil else { return }
        cancellationReason = reason
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
        state = .inactive
        onStateChange?(self)
        onCancel?(self, reason)
    }
}

@MainActor
final class PrerenderManager: NSObject, WKNavigationDelegate {
    static let shared = PrerenderManager()

    private var hosts: [UUID: PrerenderHost] = [:]
    private let maxHosts = 2
    private let activationTimeout: TimeInterval = 10
    private let maxHiddenDuration: TimeInterval = 60

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.cancelAll(reason: .memoryPressureAfterTriggered)
            }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.cancelAll(reason: .triggerBackgrounded)
            }
        }
    }

    var hostCount: Int { hosts.count }

    @discardableResult
    func startPrerender(
        url: URL,
        html: String?,
        eagerness: SpeculationEagerness,
        configuration: WKWebViewConfiguration? = nil
    ) -> PrerenderHost {
        for host in hosts.values where host.matches(url) && host.state != .activated {
            return host
        }
        evictOverflowHosts()
        let host = PrerenderHost(url: url, eagerness: eagerness)
        hosts[host.id] = host
        host.onCancel = { [weak self] host, _ in
            self?.hosts[host.id] = nil
        }
        host.start(html: html, timeout: activationTimeout, delegate: self, configuration: configuration)
        return host
    }

    func host(for url: URL) -> PrerenderHost? {
        hosts.values.first { $0.matches(url) && $0.state == .readyForActivation }
    }

    func takeReadyWebView(for url: URL) -> WKWebView? {
        guard let host = host(for: url) else { return nil }
        let webView = host.activate(expectedURL: url)
        hosts[host.id] = nil
        return webView
    }

    func cancelAll(reason: PrerenderHost.CancellationReason) {
        for host in Array(hosts.values) {
            host.cancel(reason)
        }
        hosts.removeAll()
    }

    func evictExpired() {
        let now = Date()
        for host in Array(hosts.values) {
            guard let readyAt = host.becameReadyAt else {
                if now.timeIntervalSince(host.createdAt) > maxHiddenDuration {
                    host.cancel(.tooLongToBeHidden)
                }
                continue
            }
            if now.timeIntervalSince(readyAt) > maxHiddenDuration {
                host.cancel(.tooLongToBeHidden)
            }
        }
    }

    private func evictOverflowHosts() {
        guard hosts.count >= maxHosts else { return }
        let sorted = hosts.values.sorted { $0.createdAt < $1.createdAt }
        let overflow = hosts.count - maxHosts + 1
        for host in sorted.prefix(overflow) {
            host.cancel(.speculationRuleRemoved)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let host = hosts.values.first(where: { $0.webView === webView }) else { return }
        host.markReady()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard let host = hosts.values.first(where: { $0.webView === webView }) else { return }
        host.cancel(.navigationRequestNetworkError)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard let host = hosts.values.first(where: { $0.webView === webView }) else { return }
        host.cancel(.navigationRequestNetworkError)
    }
}

@MainActor
final class BackForwardCache {
    static let shared = BackForwardCache()

    enum StoreFailureReason: String {
        case notPrimaryMainFrame
        case backForwardCacheDisabled
        case containsCacheControlNoStore
        case hasCookieInResponseHeader
        case hasCacheControlNoStoreHeader
        case cacheFull
        case httpStatusNotOk
    }

    struct Entry {
        let webView: WKWebView
        let url: URL
        let title: String?
        let cachedAt: Date
    }

    private var entries: [Entry] = []
    private let maxEntries = 2
    private let timeToLive: TimeInterval = 10 * 60

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.clear()
            }
        }
    }

    var count: Int { entries.count }

    @discardableResult
    func store(
        _ webView: WKWebView,
        url: URL,
        title: String?,
        response: HTTPURLResponse? = nil
    ) -> StoreFailureReason? {
        if let response {
            if response.statusCode != 200 { return .httpStatusNotOk }
            let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, item in
                result[String(describing: item.key).lowercased()] = String(describing: item.value).lowercased()
            }
            if let cacheControl = headers["cache-control"], cacheControl.contains("no-store") {
                return .hasCacheControlNoStoreHeader
            }
            if headers["set-cookie"] != nil {
                return .hasCookieInResponseHeader
            }
        }
        entries.removeAll { $0.url.absoluteString == url.absoluteString }
        if entries.count >= maxEntries {
            entries.removeFirst(entries.count - maxEntries + 1)
        }
        entries.append(Entry(webView: webView, url: url, title: title, cachedAt: Date()))
        return nil
    }

    func take(for url: URL) -> Entry? {
        evictExpired()
        guard let index = entries.lastIndex(where: { $0.url.absoluteString == url.absoluteString }) else {
            return nil
        }
        return entries.remove(at: index)
    }

    func evictExpired() {
        let now = Date()
        entries.removeAll { now.timeIntervalSince($0.cachedAt) > timeToLive }
    }

    func clear() {
        entries.removeAll()
    }
}

@MainActor
final class PrerenderWarmer {
    static let shared = PrerenderWarmer()

    private var pipelineInfo: PreloadPipelineInfo?
    private var prerenderID: UUID?

    private init() {}

    func warm(url: URL, html: String, pipelineInfo: PreloadPipelineInfo?) {
        guard UIApplication.shared.applicationState == .active else { return }
        self.pipelineInfo = pipelineInfo
        prerenderID = UUID()
        PrerenderManager.shared.startPrerender(
            url: url,
            html: html,
            eagerness: .immediate,
            configuration: BrowserState.shared.makeWebViewConfiguration()
        )
    }

    func takePreparedWebView(for url: URL) -> WKWebView? {
        guard let webView = PrerenderManager.shared.takeReadyWebView(for: url) else { return nil }
        if let prerenderID {
            pipelineInfo?.markPrerenderMatchedWithPrefetch(prerenderID)
        }
        pipelineInfo = nil
        prerenderID = nil
        return webView
    }

    func cancel() {
        PrerenderManager.shared.cancelAll(reason: .speculationRuleRemoved)
        pipelineInfo = nil
        prerenderID = nil
    }
}
