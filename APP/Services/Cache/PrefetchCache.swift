import Foundation
import UIKit
import Network

enum PrefetchContainerLoadState {
    case notStarted
    case eligible
    case failedIneligible
    case failedHeldback
    case started
    case determinedHead
    case failedDeterminedHead
    case completed
    case failed
}

enum PrefetchServableState {
    case shouldBlockUntilEligibilityGot
    case shouldBlockUntilHeadReceived
    case servable
    case notServable
}

enum PrefetchStatus {
    case kPrefetchNotUsedProbeFailed
    case kPrefetchNotStarted
    case kPrefetchIneligibleUserHasCookies
    case kPrefetchIneligibleSchemeIsNotHttps
    case kPrefetchNotFinishedInTime
    case kPrefetchFailedNetError
    case kPrefetchFailedNon2XX
    case kPrefetchFailedMIMENotSupported
    case kPrefetchSuccessful
    case kPrefetchIsStale
    case kPrefetchNotUsedCookiesChanged
    case kPrefetchHeldback
    case kPrefetchResponseUsed
    case kPrefetchFailedInvalidRedirect
    case kPrefetchFailedIneligibleRedirect
    case kPrefetchFailedPerPageLimitExceeded
    case kPrefetchIneligibleDataSaverEnabled
    case kPrefetchIneligibleBatterySaverEnabled
    case kPrefetchIneligiblePreloadingDisabled
    case kPrefetchEvictedForNewerPrefetch
    case kPrefetchEvictedAfterBrowsingDataRemoved
}

enum PreloadingEligibility {
    case kEligible
    case kUnspecified
    case kUserHasCookies
    case kSchemeIsNotHttps
    case kDataSaverEnabled
    case kBatterySaverEnabled
    case kPreloadingDisabled
    case kPrefetchProxyNotAvailable
}

enum PreloadingType {
    case kUnspecified
    case kPreconnect
    case kPrefetch
    case kPrerender
    case kNoStatePrefetch
    case kPrerenderUntilScript
}

@MainActor
final class PreloadPipelineInfo {
    let id = UUID()
    let plannedMaxPreloadingType: PreloadingType

    private(set) var prefetchEligibility: PreloadingEligibility = .kUnspecified
    private(set) var prefetchStatus: PrefetchStatus?
    private(set) var prerenderIDsMatchedWithPrefetch: Set<UUID> = []

    init(plannedMaxPreloadingType: PreloadingType) {
        self.plannedMaxPreloadingType = plannedMaxPreloadingType
    }

    func setPrefetchEligibility(_ eligibility: PreloadingEligibility) {
        prefetchEligibility = eligibility
    }

    func setPrefetchStatus(_ status: PrefetchStatus) {
        prefetchStatus = status
    }

    func markPrerenderMatchedWithPrefetch(_ id: UUID) {
        prerenderIDsMatchedWithPrefetch.insert(id)
    }
}

enum SpeculationEagerness: String, Comparable {
    case immediate
    case eager
    case moderate
    case conservative

    var rank: Int {
        switch self {
        case .immediate: return 3
        case .eager: return 2
        case .moderate: return 1
        case .conservative: return 0
        }
    }

    static func < (lhs: SpeculationEagerness, rhs: SpeculationEagerness) -> Bool {
        lhs.rank < rhs.rank
    }
}

enum PrefetchMatchType {
    case exact
    case noVarySearchHeader
    case noVarySearchHint
    case other
}

enum PrefetchProbeResult {
    case kNoProbing
    case kDNSProbeSuccess
    case kDNSProbeFailure
    case kTLSProbeSuccess
    case kTLSProbeFailure

    var isSuccess: Bool {
        self == .kDNSProbeSuccess || self == .kTLSProbeSuccess
    }
}

enum PrefetchSchedulerPriority: Int {
    case base = 0
    case highTest = 1
    case highAheadOfPrerender = 2
    case burstThreshold = 10
    case burstTest = 11
    case burstForPrefetchPriority = 12
    case burstAheadOfPrerender = 13
    case burstForQueryParam = 14
    case burstAheadOfImminentNavigation = 15
}

enum PrefetchPotentialCandidateCollectResult {
    case kUninitialized
    case kAvailable
    case kUnavailablePrefetchIsNotInPrefetchService
    case kUnavailableNotServable
    case kUnavailableNavigationIsNotPrerenderAndPrefetchEligibilityNotGotYet
    case kUnavailablePrefetchIsDecoy
    case kUnavailablePrefetchStatusNotUsedCookiesChanged
}

enum PrefetchServiceWorkerState {
    case kDisallowed
    case kAllowed
    case kControlled
}

enum PrefetchPotentialCandidateServingResult: Equatable {
    case kServed
    case kNotServedOtherCandidatesAreMatched
    case kNotServedCookiesChanged
    case kNotServedPrefetchWillBeDestroyed
    case kNotServedIneligiblePrefetch
    case kNotServedDeterminedNVSHeaderMismatch
    case kNotServedBlockUntilHeadTimeout
    case kNotServedLoadFailed
    case kNotServedNoCandidates
}

struct PrefetchMatchResolverAction {
    enum ActionKind {
        case drop
        case wait
        case maybeServe
    }

    let kind: ActionKind
    let loadState: PrefetchContainerLoadState
    let isExpired: Bool?

    func toServableState() -> PrefetchServableState {
        switch kind {
        case .drop: return .notServable
        case .wait: return .shouldBlockUntilHeadReceived
        case .maybeServe: return isExpired == true ? .notServable : .servable
        }
    }
}

enum PrefetchParams {
    static let containerLifetime: TimeInterval = 10 * 60
    static let cacheableDuration: TimeInterval = 300
    static let mainframeBodyLengthLimit = 5 * 1024 * 1024
    static let timeoutDuration: TimeInterval = 10
    static let reusableBodySizeLimit = 4 * 1024 * 1024
    static let immediateLimit = 50
    static let conservativeLimit = 2
    static let eagerModerateLimit = 6
    static let schedulerBaseActiveSetLimit = 3
    static let schedulerBurstActiveSetLimit = 10
    static let canaryCacheHours = 24
    static let canaryTimeout: TimeInterval = 5
    static let canaryRetries = 1

    static func blockUntilHeadTimeout(for eagerness: SpeculationEagerness) -> TimeInterval {
        switch eagerness {
        case .immediate, .eager: return 1
        case .moderate, .conservative: return 0
        }
    }
}

@MainActor
protocol PrefetchContainerObserver: AnyObject {
    func onWillBeDestroyed(_ container: PrefetchContainer)
    func onGotInitialEligibility(_ container: PrefetchContainer)
    func onDeterminedHead(_ container: PrefetchContainer)
    func onPrefetchCompletedOrFailed(_ container: PrefetchContainer)
    func onPrefetchStale(_ container: PrefetchContainer)
}

@MainActor
private final class WeakPrefetchContainerObserver {
    weak var observer: PrefetchContainerObserver?

    init(_ observer: PrefetchContainerObserver) {
        self.observer = observer
    }
}

struct PrefetchKey: Hashable, Comparable {
    let networkIsolationKey: NetworkIsolationKey
    let url: URL

    init(url: URL, networkIsolationKey: NetworkIsolationKey? = nil) {
        self.networkIsolationKey = networkIsolationKey ?? NetworkIsolationKey(url: url)
        self.url = url
    }

    func withNewURL(_ newURL: URL) -> PrefetchKey {
        PrefetchKey(url: newURL, networkIsolationKey: networkIsolationKey)
    }

    func nonURLPartIsSame(_ other: PrefetchKey) -> Bool {
        networkIsolationKey == other.networkIsolationKey
    }

    static func < (lhs: PrefetchKey, rhs: PrefetchKey) -> Bool {
        if lhs.networkIsolationKey != rhs.networkIsolationKey {
            return lhs.networkIsolationKey < rhs.networkIsolationKey
        }
        return lhs.url.absoluteString < rhs.url.absoluteString
    }
}

struct NoVarySearchData: Equatable {
    var affectedParams: Set<String>
    var varyOnKeyOrder: Bool
    var varyByDefault: Bool

    static func parse(_ header: String?) -> NoVarySearchData? {
        guard let header, !header.isEmpty else { return nil }

        var varyOnKeyOrder = true
        var varyByDefault = true
        var affectedParams: Set<String> = []

        for member in splitDictionaryMembers(header) {
            let (key, value) = splitMember(member)
            switch key.lowercased() {
            case "key-order":
                varyOnKeyOrder = !(parseBoolean(value) ?? true)
            case "params":
                if let list = parseStringList(value) {
                    affectedParams = Set(list)
                } else if let boolean = parseBoolean(value) {
                    varyByDefault = !boolean
                } else {
                    return nil
                }
            case "except":
                guard !varyByDefault, let list = parseStringList(value) else { return nil }
                affectedParams = Set(list)
            default:
                continue
            }
        }

        guard !(affectedParams.isEmpty && varyByDefault && varyOnKeyOrder) else { return nil }
        return NoVarySearchData(
            affectedParams: affectedParams,
            varyOnKeyOrder: varyOnKeyOrder,
            varyByDefault: varyByDefault
        )
    }

    func areEquivalent(_ a: URL, _ b: URL) -> Bool {
        Self.baseURLString(a) == Self.baseURLString(b) && canonicalizeQuery(a) == canonicalizeQuery(b)
    }

    func canonicalizeQuery(_ url: URL) -> String {
        var items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if varyByDefault {
            items.removeAll { affectedParams.contains($0.name) }
        } else {
            items.removeAll { !affectedParams.contains($0.name) }
        }
        if !varyOnKeyOrder {
            items.sort { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        }
        return items.map { item in
            let value = item.value ?? ""
            return value.isEmpty ? item.name : "\(item.name)=\(value)"
        }.joined(separator: "&")
    }

    private static func baseURLString(_ url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.fragment = nil
        return components?.string ?? url.absoluteString
    }

    private static func splitDictionaryMembers(_ header: String) -> [String] {
        var members: [String] = []
        var current = ""
        var depth = 0
        var quoted = false
        var escaped = false
        for character in header {
            if escaped {
                current.append(character)
                escaped = false
                continue
            }
            if character == "\\" && quoted {
                current.append(character)
                escaped = true
                continue
            }
            if character == "\"" {
                quoted.toggle()
                current.append(character)
                continue
            }
            if !quoted {
                if character == "(" { depth += 1 }
                if character == ")" { depth = max(0, depth - 1) }
                if character == "," && depth == 0 {
                    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { members.append(trimmed) }
                    current = ""
                    continue
                }
            }
            current.append(character)
        }
        let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { members.append(trimmed) }
        return members
    }

    private static func splitMember(_ member: String) -> (String, String?) {
        var depth = 0
        var quoted = false
        for (index, character) in member.enumerated() {
            if character == "\"" { quoted.toggle() }
            guard !quoted else { continue }
            if character == "(" { depth += 1 }
            if character == ")" { depth = max(0, depth - 1) }
            if character == "=" && depth == 0 {
                let key = String(member[member.startIndex..<member.index(member.startIndex, offsetBy: index)])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let value = String(member[member.index(member.startIndex, offsetBy: index + 1)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (key, value)
            }
        }
        return (member.trimmingCharacters(in: .whitespacesAndNewlines), nil)
    }

    private static func parseBoolean(_ value: String?) -> Bool? {
        guard let value else { return true }
        switch value.lowercased() {
        case "?1", "1", "true": return true
        case "?0", "0", "false": return false
        default: return nil
        }
    }

    private static func parseStringList(_ value: String?) -> [String]? {
        guard let value, value.hasPrefix("("), value.hasSuffix(")") else { return nil }
        let inner = String(value.dropFirst().dropLast())
        let items = inner.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" })
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
            .compactMap { $0.removingPercentEncoding }
            .filter { !$0.isEmpty }
        return items
    }
}

@MainActor
final class PrefetchDataPipeTee {
    enum State {
        case loading
        case sizeExceededNoTarget
        case sizeExceeded
        case loaded
    }

    let bufferLimit: Int
    private(set) var state: State = .loading
    private(set) var receivedBytes = 0
    private var buffer = Data()

    init(bufferLimit: Int) {
        self.bufferLimit = bufferLimit
    }

    func write(_ data: Data) {
        receivedBytes += data.count
        guard state == .loading else { return }
        if receivedBytes > bufferLimit {
            buffer.removeAll()
            state = .sizeExceededNoTarget
        } else {
            buffer.append(data)
        }
    }

    func finish() {
        if state == .loading {
            state = .loaded
        }
    }

    var bufferedData: Data {
        buffer
    }

    var canReuseBody: Bool {
        state == .loaded
    }
}

@MainActor
final class PrefetchResponseReader {
    enum LoadState {
        case started
        case redirectHandled
        case responseReceived
        case failedResponseReceived
        case completed
        case failed
        case failedRedirect
    }

    var loadState: LoadState = .started
    var head: HTTPURLResponse?
    var body: Data?
    var responseCompleteTime: Date?
    var cookieNames: [String]?
    var cookieHash: UInt64?
    let tee = PrefetchDataPipeTee(bufferLimit: PrefetchParams.reusableBodySizeLimit)

    func configureCookieIndices(_ header: String?, vary: String?, url: URL) {
        guard let names = PrefetchCookieListener.parseCookieIndices(header, vary: vary) else { return }
        cookieNames = names
        cookieHash = PrefetchCookieListener.cookieHash(for: names, url: url)
    }

    func matchesCookieIndices(_ cookies: [(String, String)]) -> Bool {
        guard let cookieNames else { return true }
        let value = cookieNames.sorted().compactMap { name in
            cookies.first { $0.0 == name }.map { "\($0.0)=\($0.1)" }
        }.joined(separator: ";")
        return PrefetchCookieListener.hash(value) == cookieHash
    }

    func servable(cacheableDuration: TimeInterval) -> Bool {
        guard loadState == .responseReceived || loadState == .completed else { return false }
        guard let head, let body, !body.isEmpty else { return false }
        guard (200...299).contains(head.statusCode) else { return false }
        if let responseCompleteTime {
            guard Date().timeIntervalSince(responseCompleteTime) <= cacheableDuration else { return false }
        }
        return true
    }

    func isWaitingForResponse() -> Bool {
        loadState == .started
    }
}

@MainActor
final class PrefetchCookieListener {
    private let url: URL
    private let initialSnapshot: String
    private var paused = false
    private var terminated = false
    private(set) var haveCookiesChanged = false

    init(url: URL) {
        self.url = url
        self.initialSnapshot = Self.snapshot(for: url)
    }

    func pauseListening() {
        paused = true
    }

    func resumeListening() {
        paused = false
        check()
    }

    func terminateListening() {
        terminated = true
        check()
    }

    func check() {
        guard !paused, !terminated else { return }
        if Self.snapshot(for: url) != initialSnapshot {
            haveCookiesChanged = true
        }
    }

    static func snapshot(for url: URL) -> String {
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        return cookies.sorted { $0.name < $1.name }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: ";")
    }

    static func parseCookieIndices(_ header: String?, vary: String?) -> [String]? {
        let varyValue = (vary ?? "").lowercased()
        guard let header, varyValue.contains("cookie") || varyValue.contains("*") else { return nil }
        let names = header.split(separator: ",")
            .map {
                String($0)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
            .filter { !$0.isEmpty }
        return names.isEmpty ? nil : names
    }

    static func cookieHash(for names: [String], url: URL) -> UInt64 {
        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        let value = names.sorted().compactMap { name in
            cookies.first { $0.name == name }.map { "\($0.name)=\($0.value)" }
        }.joined(separator: ";")
        return hash(value)
    }

    static func hash(_ text: String) -> UInt64 {
        var value: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            value ^= UInt64(byte)
            value = value &* 1099511628211
        }
        return value
    }
}

enum PrefetchCanaryCheckType {
    case dns
    case tls
}

@MainActor
final class PrefetchCanaryChecker {
    struct CacheEntry {
        let success: Bool
        let lastModified: Date
    }

    private let type: PrefetchCanaryCheckType
    private let url: URL
    private let retryBackoff = BackoffEntry(policy: .canaryRetry)
    private var cache: [String: CacheEntry] = [:]
    private var networkKey = "default"
    private(set) var isActive = false
    private(set) var lastResult: Bool?

    init(type: PrefetchCanaryCheckType, url: URL) {
        self.type = type
        self.url = url
    }

    func setNetworkKey(_ key: String) {
        guard key != networkKey else { return }
        networkKey = key
        if let cached = cache[key],
           Date().timeIntervalSince(cached.lastModified) < TimeInterval(PrefetchParams.canaryCacheHours * 3600) {
            lastResult = cached.success
        } else {
            lastResult = nil
        }
    }

    func canaryCheckSuccessful() async -> Bool? {
        if let cached = cache[networkKey],
           Date().timeIntervalSince(cached.lastModified) < TimeInterval(PrefetchParams.canaryCacheHours * 3600) {
            lastResult = cached.success
            return cached.success
        }
        return await runChecks()
    }

    func runChecksIfNeeded() async {
        _ = await canaryCheckSuccessful()
    }

    private func runChecks() async -> Bool? {
        isActive = true
        defer { isActive = false }
        for attempt in 0...PrefetchParams.canaryRetries {
            let success = await performCheck()
            retryBackoff.informOfRequest(success)
            if success {
                cache[networkKey] = CacheEntry(success: true, lastModified: Date())
                lastResult = true
                return true
            }
            if attempt < PrefetchParams.canaryRetries {
                let delay = retryBackoff.timeUntilRelease
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                }
            }
        }
        cache[networkKey] = CacheEntry(success: false, lastModified: Date())
        lastResult = false
        return false
    }

    private func performCheck() async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = PrefetchParams.canaryTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return (200...399).contains(http.statusCode)
        } catch {
            return false
        }
    }
}

private final class PrefetchOnce: @unchecked Sendable {
    private let lock = UnfairLock()
    private var done = false

    func run(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        done = true
        body()
    }
}

@MainActor
final class PrefetchOriginProber {
    private let dnsChecker: PrefetchCanaryChecker
    private let tlsChecker: PrefetchCanaryChecker
    private let pathMonitor = NWPathMonitor()

    init(
        dnsCanaryURL: URL = URL(string: "https://dns.google")!,
        tlsCanaryURL: URL = URL(string: "https://www.google.com")!
    ) {
        dnsChecker = PrefetchCanaryChecker(type: .dns, url: dnsCanaryURL)
        tlsChecker = PrefetchCanaryChecker(type: .tls, url: tlsCanaryURL)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let key = path.usesInterfaceType(.wifi)
                ? "wifi"
                : path.usesInterfaceType(.cellular) ? "cellular" : "other"
            Task { @MainActor in
                self?.dnsChecker.setNetworkKey(key)
                self?.tlsChecker.setNetworkKey(key)
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.app.prefetch.pathmonitor", qos: .utility))
    }

    deinit {
        pathMonitor.cancel()
    }

    func runCanaryChecksIfNeeded() async {
        await dnsChecker.runChecksIfNeeded()
        await tlsChecker.runChecksIfNeeded()
    }

    func shouldProbeOrigins() -> Bool {
        dnsChecker.lastResult == false
    }

    func probe(_ url: URL, useTLS: Bool = false) async -> PrefetchProbeResult {
        if useTLS {
            return await probeTLS(url)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = PrefetchParams.canaryTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...399).contains(http.statusCode) else {
                return .kDNSProbeFailure
            }
            return .kDNSProbeSuccess
        } catch {
            return .kDNSProbeFailure
        }
    }

    private func probeTLS(_ url: URL) async -> PrefetchProbeResult {
        guard let host = url.host else { return .kTLSProbeFailure }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: 443, using: .tls)
        return await withCheckedContinuation { continuation in
            let once = PrefetchOnce()
            let finish: @Sendable (PrefetchProbeResult) -> Void = { result in
                once.run {
                    continuation.resume(returning: result)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(.kTLSProbeSuccess)
                    connection.cancel()
                case .failed:
                    finish(.kTLSProbeFailure)
                default:
                    break
                }
            }
            connection.start(queue: DispatchQueue(label: "com.app.prefetch.tlsprobe", qos: .utility, attributes: .concurrent))
            DispatchQueue.main.asyncAfter(deadline: .now() + PrefetchParams.canaryTimeout) {
                finish(.kTLSProbeFailure)
                connection.cancel()
            }
        }
    }
}

@MainActor
final class PrefetchIsolatedNetworkContext {
    let session: URLSession
    private(set) var isolatedCookies: [HTTPCookie] = []

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        session = URLSession(configuration: configuration)
    }

    func storeCookies(from response: HTTPURLResponse, for url: URL) {
        let fields = response.allHeaderFields.reduce(into: [String: String]()) { result, entry in
            result[String(describing: entry.key)] = String(describing: entry.value)
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        isolatedCookies.append(contentsOf: cookies)
    }

    func copyCookiesToDefaultContext() {
        for cookie in isolatedCookies {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    func closeIdleConnections() {
        session.finishTasksAndInvalidate()
    }
}

@MainActor
final class PrefetchSingleRedirectHop {
    enum CookieCopyStatus {
        case notStarted
        case inProgress
        case completed
    }

    let url: URL
    let responseReader: PrefetchResponseReader
    let cookieListener: PrefetchCookieListener
    var isIsolatedNetworkContextRequired = false
    var isolatedNetworkContext: PrefetchIsolatedNetworkContext?
    private(set) var cookieCopyStatus: CookieCopyStatus = .notStarted
    // Multiple callers can wait for the same copy; a single slot would strand all
    // but the last registrant's continuation.
    private var cookieCopyCompletions: [() -> Void] = []

    init(url: URL) {
        self.url = url
        self.responseReader = PrefetchResponseReader()
        self.cookieListener = PrefetchCookieListener(url: url)
    }

    func haveDefaultContextCookiesChanged() -> Bool {
        cookieListener.check()
        return cookieListener.haveCookiesChanged
    }

    func copyIsolatedCookies() -> Bool {
        guard let isolatedNetworkContext, cookieCopyStatus != .completed else { return false }
        if cookieCopyStatus == .inProgress { return true }
        cookieCopyStatus = .inProgress
        let cookies = isolatedNetworkContext.isolatedCookies
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            for cookie in cookies {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
            self.cookieCopyStatus = .completed
            let completions = self.cookieCopyCompletions
            self.cookieCopyCompletions = []
            completions.forEach { $0() }
        }
        return true
    }

    var isIsolatedCookieCopyInProgress: Bool {
        cookieCopyStatus == .inProgress
    }

    func setOnCookieCopyCompleteCallback(_ completion: @escaping () -> Void) {
        if cookieCopyStatus == .completed {
            completion()
            return
        }
        cookieCopyCompletions.append(completion)
    }
}

@MainActor
final class PrefetchContainer {
    let key: PrefetchKey
    let eagerness: SpeculationEagerness
    let createdAt: Date

    var loadState: PrefetchContainerLoadState = .notStarted
    var status: PrefetchStatus?
    var responseHead: HTTPURLResponse?
    var redirectChain: [PrefetchSingleRedirectHop] = []
    var indexRedirectChainToServe = 0
    var noVarySearchHint: NoVarySearchData?
    var noVarySearchHeader: NoVarySearchData?
    var completedAt: Date?
    var lastError: Error?
    var isDecoy = false
    var schedulerPriority: PrefetchSchedulerPriority = .base
    var lastMatchMissedAt: Date?
    var initialEligibility: PreloadingEligibility = .kEligible
    var pipelineInfo: PreloadPipelineInfo?
    var serviceWorkerState: PrefetchServiceWorkerState = .kDisallowed
    private var observers: [WeakPrefetchContainerObserver] = []

    var currentHop: PrefetchSingleRedirectHop? {
        guard !redirectChain.isEmpty else { return nil }
        return redirectChain[min(indexRedirectChainToServe, redirectChain.count - 1)]
    }

    var responseReader: PrefetchResponseReader? {
        currentHop?.responseReader
    }

    var cookieListener: PrefetchCookieListener? {
        currentHop?.cookieListener
    }

    var body: Data? {
        currentHop?.responseReader.body
    }

    init(key: PrefetchKey, eagerness: SpeculationEagerness, noVarySearchHint: NoVarySearchData? = nil) {
        self.key = key
        self.eagerness = eagerness
        self.createdAt = Date()
        self.noVarySearchHint = noVarySearchHint
        self.redirectChain = [PrefetchSingleRedirectHop(url: key.url)]
    }

    func addRedirectHop(_ url: URL) {
        guard redirectChain.last?.url != url else { return }
        let hop = PrefetchSingleRedirectHop(url: url)
        // Redirects continue the same prefetch: inherit the isolation flag and context
        // so later requests stay on the isolated session and serving still validates.
        hop.isIsolatedNetworkContextRequired = redirectChain.last?.isIsolatedNetworkContextRequired ?? false
        hop.isolatedNetworkContext = redirectChain.last?.isolatedNetworkContext
        redirectChain.append(hop)
        indexRedirectChainToServe = redirectChain.count - 1
    }

    func addObserver(_ observer: PrefetchContainerObserver) {
        observers.removeAll { $0.observer === observer }
        observers.append(WeakPrefetchContainerObserver(observer))
    }

    func removeObserver(_ observer: PrefetchContainerObserver) {
        observers.removeAll { $0.observer === observer }
    }

    func willBeDestroyed() {
        notifyObservers { $0.onWillBeDestroyed(self) }
    }

    func gotInitialEligibility() {
        notifyObservers { $0.onGotInitialEligibility(self) }
    }

    func determinedHead() {
        notifyObservers { $0.onDeterminedHead(self) }
    }

    func completedOrFailed() {
        notifyObservers { $0.onPrefetchCompletedOrFailed(self) }
    }

    func stale() {
        notifyObservers { $0.onPrefetchStale(self) }
    }

    private func notifyObservers(_ notify: (PrefetchContainerObserver) -> Void) {
        for wrapper in observers {
            guard let observer = wrapper.observer else { continue }
            notify(observer)
        }
    }

    func isNoVarySearchHeaderMatch(_ url: URL) -> Bool {
        guard let noVarySearchHeader else { return false }
        return noVarySearchHeader.areEquivalent(currentHop?.url ?? key.url, url)
    }

    func shouldWaitForNoVarySearchHeader(_ url: URL) -> Bool {
        guard let noVarySearchHint, noVarySearchHeader == nil else { return false }
        guard loadState == .started || loadState == .determinedHead else { return false }
        return noVarySearchHint.areEquivalent(currentHop?.url ?? key.url, url)
    }

    func servableState(now: Date, cacheableDuration: TimeInterval) -> PrefetchServableState {
        switch loadState {
        case .notStarted, .eligible, .failedIneligible, .failedHeldback:
            return .shouldBlockUntilEligibilityGot
        case .started, .determinedHead:
            return .shouldBlockUntilHeadReceived
        case .completed:
            guard status == .kPrefetchSuccessful, isDecoy == false else { return .notServable }
            guard let responseReader, responseReader.servable(cacheableDuration: cacheableDuration) else { return .notServable }
            let completed = completedAt ?? createdAt
            guard now.timeIntervalSince(completed) <= cacheableDuration else { return .notServable }
            return .servable
        case .failedDeterminedHead, .failed:
            return .notServable
        }
    }

    func matchResolverAction(now: Date, cacheableDuration: TimeInterval) -> PrefetchMatchResolverAction {
        let state = servableState(now: now, cacheableDuration: cacheableDuration)
        switch state {
        case .shouldBlockUntilEligibilityGot:
            return PrefetchMatchResolverAction(kind: .drop, loadState: loadState, isExpired: nil)
        case .shouldBlockUntilHeadReceived:
            return PrefetchMatchResolverAction(kind: .wait, loadState: loadState, isExpired: nil)
        case .servable:
            return PrefetchMatchResolverAction(kind: .maybeServe, loadState: loadState, isExpired: false)
        case .notServable:
            return PrefetchMatchResolverAction(kind: .drop, loadState: loadState, isExpired: true)
        }
    }
}

@MainActor
final class PrefetchDocumentManager {
    private(set) var allPrefetches: [PrefetchKey: PrefetchContainer] = [:]
    private var completedImmediatePrefetches: [PrefetchKey] = []
    private var completedNonImmediatePrefetches: [PrefetchKey] = []
    private var failedOrDiscarded: Set<PrefetchKey> = []

    func canPrefetchNow(_ next: PrefetchContainer) -> (canPrefetch: Bool, evict: PrefetchKey?) {
        guard UIApplication.shared.applicationState == .active else { return (false, nil) }

        let limit = Self.limit(for: next.eagerness)
        if Self.isImmediate(next.eagerness) {
            return (completedImmediatePrefetches.count < limit, nil)
        }
        if completedNonImmediatePrefetches.count < limit {
            return (true, nil)
        }
        return (true, completedNonImmediatePrefetches.first)
    }

    func insert(_ container: PrefetchContainer) {
        allPrefetches[container.key] = container
    }

    func onPrefetchCompletedOrFailed(_ container: PrefetchContainer) {
        guard container.status == .kPrefetchSuccessful else { return }
        if Self.isImmediate(container.eagerness) {
            completedImmediatePrefetches.append(container.key)
        } else {
            completedNonImmediatePrefetches.append(container.key)
        }
    }

    func onWillBeDestroyed(_ container: PrefetchContainer) {
        container.willBeDestroyed()
        allPrefetches[container.key] = nil
        if Self.isImmediate(container.eagerness) {
            completedImmediatePrefetches.removeAll { $0 == container.key }
        } else {
            completedNonImmediatePrefetches.removeAll { $0 == container.key }
        }
    }

    func evict(_ key: PrefetchKey) {
        guard let container = allPrefetches[key] else { return }
        container.status = .kPrefetchEvictedForNewerPrefetch
        failedOrDiscarded.insert(key)
        onWillBeDestroyed(container)
    }

    func markFailedOrDiscarded(_ key: PrefetchKey) {
        failedOrDiscarded.insert(key)
    }

    func isPrefetchAttemptFailedOrDiscarded(_ key: PrefetchKey) -> Bool {
        failedOrDiscarded.contains(key)
    }

    func removeAll() {
        allPrefetches.removeAll()
        completedImmediatePrefetches.removeAll()
        completedNonImmediatePrefetches.removeAll()
        failedOrDiscarded.removeAll()
    }

    private static func isImmediate(_ eagerness: SpeculationEagerness) -> Bool {
        eagerness == .immediate
    }

    private static func limit(for eagerness: SpeculationEagerness) -> Int {
        switch eagerness {
        case .immediate: return PrefetchParams.immediateLimit
        case .eager, .moderate: return PrefetchParams.eagerModerateLimit
        case .conservative: return PrefetchParams.conservativeLimit
        }
    }
}

struct PrefetchQueueItem {
    let container: PrefetchContainer
    var priority: PrefetchSchedulerPriority
}

@MainActor
final class PrefetchQueue {
    private var items: [PrefetchQueueItem] = []

    var count: Int { items.count }

    func push(_ container: PrefetchContainer, priority: PrefetchSchedulerPriority) {
        items.removeAll { $0.container.key == container.key }
        items.append(PrefetchQueueItem(container: container, priority: priority))
        items.sort { $0.priority.rawValue > $1.priority.rawValue }
    }

    func pop(where predicate: (PrefetchContainer) -> Bool, threshold: PrefetchSchedulerPriority) -> PrefetchQueueItem? {
        guard let index = items.firstIndex(where: { item in
            item.priority.rawValue >= threshold.rawValue && predicate(item.container)
        }) else { return nil }
        return items.remove(at: index)
    }

    func remove(_ container: PrefetchContainer) {
        items.removeAll { $0.container.key == container.key }
    }

    func removeAll() {
        items.removeAll()
    }

    func updatePriority(_ container: PrefetchContainer, priority: PrefetchSchedulerPriority) {
        guard let index = items.firstIndex(where: { $0.container.key == container.key }) else { return }
        items[index].priority = priority
        items.sort { $0.priority.rawValue > $1.priority.rawValue }
    }
}

@MainActor
final class PrefetchScheduler {
    weak var service: PrefetchService?

    private let queue = PrefetchQueue()
    private var activeSet: Set<PrefetchKey> = []

    func pushAndProgress(_ container: PrefetchContainer) {
        queue.push(container, priority: container.schedulerPriority)
        progress()
    }

    func removeAndProgress(_ container: PrefetchContainer) {
        queue.remove(container)
        activeSet.remove(container.key)
        progress()
    }

    func notifyAttributeMightChangedAndProgress(_ container: PrefetchContainer) {
        queue.updatePriority(container, priority: container.schedulerPriority)
        progress()
    }

    func reset() {
        queue.removeAll()
        activeSet.removeAll()
    }

    private func progress() {
        while activeSet.count < PrefetchParams.schedulerBaseActiveSetLimit {
            let item = queue.pop(
                where: {
                    $0.schedulerPriority.rawValue < PrefetchSchedulerPriority.burstThreshold.rawValue
                        && !activeSet.contains($0.key)
                },
                threshold: .base
            )
            guard let item else { break }
            activeSet.insert(item.container.key)
            service?.startSinglePrefetch(item.container)
        }

        while activeSet.count < PrefetchParams.schedulerBaseActiveSetLimit + PrefetchParams.schedulerBurstActiveSetLimit {
            let item = queue.pop(
                where: {
                    $0.schedulerPriority.rawValue >= PrefetchSchedulerPriority.burstThreshold.rawValue
                        && !activeSet.contains($0.key)
                },
                threshold: .burstThreshold
            )
            guard let item else { break }
            activeSet.insert(item.container.key)
            service?.startSinglePrefetch(item.container)
        }
    }
}

@MainActor
enum PrefetchURLInterceptor {
    static func matchType(for container: PrefetchContainer, navigationURL: URL) -> PrefetchMatchType {
        let currentURL = container.currentHop?.url ?? container.key.url
        if currentURL == navigationURL {
            return .exact
        }
        if container.isNoVarySearchHeaderMatch(navigationURL) {
            return .noVarySearchHeader
        }
        if container.shouldWaitForNoVarySearchHeader(navigationURL) {
            return .noVarySearchHint
        }
        return .other
    }
}

@MainActor
struct PrefetchServingHandle {
    weak var container: PrefetchContainer?

    init(_ container: PrefetchContainer) {
        self.container = container
    }

    var isValid: Bool { container != nil }

    func haveDefaultContextCookiesChanged() -> Bool {
        guard let container else { return true }
        return container.currentHop?.haveDefaultContextCookiesChanged() ?? true
    }

    var canReuseBody: Bool {
        container?.currentHop?.responseReader.tee.canReuseBody ?? false
    }

    func isIsolatedNetworkContextRequiredToServe() -> Bool {
        container?.currentHop?.isIsolatedNetworkContextRequired ?? false
    }

    func copyIsolatedCookies() -> Bool {
        container?.currentHop?.copyIsolatedCookies() ?? false
    }

    var isIsolatedCookieCopyInProgress: Bool {
        container?.currentHop?.isIsolatedCookieCopyInProgress ?? false
    }

    func setOnCookieCopyCompleteCallback(_ completion: @escaping () -> Void) {
        container?.currentHop?.setOnCookieCopyCompleteCallback(completion)
    }

    func doesCurrentURLToServeMatch(_ url: URL) -> Bool {
        guard let container else { return false }
        let matchType = PrefetchURLInterceptor.matchType(for: container, navigationURL: url)
        return matchType == .exact || matchType == .noVarySearchHeader
    }

    func matchesCookieIndices(_ cookies: [(String, String)]) -> Bool {
        container?.responseReader?.matchesCookieIndices(cookies) ?? false
    }

    func onPrefetchProbeResult(_ result: PrefetchProbeResult) -> Bool {
        result.isSuccess
    }

    func validateForServing(prober: PrefetchOriginProber?) async -> PrefetchPotentialCandidateServingResult {
        guard let container, isValid else { return .kNotServedPrefetchWillBeDestroyed }
        guard !haveDefaultContextCookiesChanged() else { return .kNotServedCookiesChanged }
        guard container.servableState(
            now: Date(),
            cacheableDuration: PrefetchParams.cacheableDuration
        ) == .servable else { return .kNotServedIneligiblePrefetch }

        if let reader = container.currentHop?.responseReader, reader.cookieNames != nil {
            let url = container.currentHop?.url ?? container.key.url
            let cookies = (HTTPCookieStorage.shared.cookies(for: url) ?? []).map { ($0.name, $0.value) }
            guard matchesCookieIndices(cookies) else { return .kNotServedCookiesChanged }
        }

        if isIsolatedNetworkContextRequiredToServe(), copyIsolatedCookies() {
            guard let hop = container.currentHop else { return .kNotServedPrefetchWillBeDestroyed }
            await withCheckedContinuation { continuation in
                let once = PrefetchOnce()
                hop.setOnCookieCopyCompleteCallback {
                    once.run {
                        continuation.resume()
                    }
                }
            }
        }

        if isIsolatedNetworkContextRequiredToServe(), let prober, prober.shouldProbeOrigins() {
            let url = container.currentHop?.url ?? container.key.url
            let result = await prober.probe(url)
            guard onPrefetchProbeResult(result) else { return .kNotServedIneligiblePrefetch }
        }

        guard isValid, container.servableState(
            now: Date(),
            cacheableDuration: PrefetchParams.cacheableDuration
        ) == .servable else { return .kNotServedLoadFailed }
        return .kServed
    }

    func createRequestBody() -> String? {
        guard let container, let body = container.body else { return nil }
        guard body.count <= PrefetchParams.mainframeBodyLengthLimit else { return nil }
        return String(data: body, encoding: .utf8)
    }
}

@MainActor
final class PrefetchMatchResolver: PrefetchContainerObserver {
    struct Candidate {
        let container: PrefetchContainer
        let collectResult: PrefetchPotentialCandidateCollectResult
        let servableState: PrefetchServableState
    }

    private let service: PrefetchService
    private let navigationURL: URL
    private var candidates: [PrefetchKey: PrefetchServableState] = [:]
    private var completion: ((PrefetchServingHandle?, PrefetchPotentialCandidateServingResult) -> Void)?
    private var selfRetain: PrefetchMatchResolver?
    private var finished = false

    private init(service: PrefetchService, url: URL) {
        self.service = service
        self.navigationURL = url
    }

    static func findPrefetch(in service: PrefetchService, for url: URL) async -> PrefetchServingHandle? {
        let result = await findPrefetchResult(in: service, for: url)
        return result.handle
    }

    static func findPrefetchResult(
        in service: PrefetchService,
        for url: URL
    ) async -> (handle: PrefetchServingHandle?, result: PrefetchPotentialCandidateServingResult) {
        await withCheckedContinuation { continuation in
            Task { @MainActor in
                let resolver = PrefetchMatchResolver(service: service, url: url)
                resolver.selfRetain = resolver
                resolver.completion = { handle, result in
                    continuation.resume(returning: (handle, result))
                }
                resolver.start()
            }
        }
    }

    static func collectPotentialMatchPrefetchContainers(
        in service: PrefetchService,
        for url: URL
    ) -> [Candidate] {
        let navigationKey = PrefetchKey(url: url)
        let now = Date()
        let baseURL = service.baseURLWithoutQueryAndFragment(for: navigationKey.url)
        var result: [Candidate] = []

        for (key, container) in service.allPrefetches {
            guard key.nonURLPartIsSame(navigationKey) else { continue }
            guard container.serviceWorkerState == .kDisallowed else { continue }
            let currentURL = container.currentHop?.url ?? container.key.url
            guard currentURL.absoluteString.hasPrefix(baseURL) else { continue }
            guard service.baseURLWithoutQueryAndFragment(for: currentURL) == baseURL else { continue }

            let matchType = PrefetchURLInterceptor.matchType(for: container, navigationURL: url)
            guard matchType != .other else { continue }

            let servable = container.servableState(now: now, cacheableDuration: PrefetchParams.cacheableDuration)
            let collectResult = judgeCandidateCollectResult(container, servableState: servable)
            result.append(Candidate(
                container: container,
                collectResult: collectResult,
                servableState: servable
            ))
        }
        return result
    }

    func onWillBeDestroyed(_ container: PrefetchContainer) {
        candidates[container.key] = nil
        recheck()
    }

    func onGotInitialEligibility(_ container: PrefetchContainer) {
        recheck()
    }

    func onDeterminedHead(_ container: PrefetchContainer) {
        recheck()
    }

    func onPrefetchCompletedOrFailed(_ container: PrefetchContainer) {
        recheck()
    }

    func onPrefetchStale(_ container: PrefetchContainer) {
        candidates[container.key] = nil
        recheck()
    }

    private func start() {
        let collected = Self.collectPotentialMatchPrefetchContainers(in: service, for: navigationURL)
        let available = collected.filter { $0.collectResult == .kAvailable }

        if let servable = available.first(where: { $0.servableState == .servable }) {
            let handle = PrefetchServingHandle(servable.container)
            if handle.haveDefaultContextCookiesChanged() {
                servable.container.status = .kPrefetchNotUsedCookiesChanged
                finish(nil, .kNotServedCookiesChanged)
            } else {
                finish(handle, .kServed)
            }
            return
        }

        let waiting = available.filter { $0.servableState == .shouldBlockUntilHeadReceived }
        guard !waiting.isEmpty else {
            finish(nil, .kNotServedNoCandidates)
            return
        }

        for candidate in waiting {
            let key = candidate.container.key
            candidates[key] = candidate.servableState
            candidate.container.addObserver(self)
            let timeout = PrefetchParams.blockUntilHeadTimeout(for: candidate.container.eagerness)
            guard timeout > 0 else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.onTimeout(key)
            }
        }
    }

    private func recheck() {
        guard !finished else { return }
        for key in Array(candidates.keys) {
            guard let container = service.allPrefetches[key] else {
                candidates[key] = nil
                continue
            }
            let handle = PrefetchServingHandle(container)
            if handle.haveDefaultContextCookiesChanged() {
                container.status = .kPrefetchNotUsedCookiesChanged
                candidates[key] = nil
                continue
            }
            let state = container.servableState(
                now: Date(),
                cacheableDuration: PrefetchParams.cacheableDuration
            )
            if state == .servable {
                finish(handle, .kServed)
                return
            }
            if state == .notServable {
                candidates[key] = nil
            }
        }
        if candidates.isEmpty {
            finish(nil, .kNotServedNoCandidates)
        }
    }

    private func onTimeout(_ key: PrefetchKey) {
        guard !finished, candidates[key] != nil else { return }
        candidates[key] = nil
        if candidates.isEmpty {
            finish(nil, .kNotServedBlockUntilHeadTimeout)
        }
    }

    private func finish(
        _ handle: PrefetchServingHandle?,
        _ result: PrefetchPotentialCandidateServingResult
    ) {
        guard !finished else { return }
        finished = true
        for key in Array(candidates.keys) {
            service.allPrefetches[key]?.removeObserver(self)
        }
        candidates.removeAll()
        let completion = self.completion
        self.completion = nil
        selfRetain = nil
        completion?(handle, result)
    }

    private static func judgeCandidateCollectResult(
        _ container: PrefetchContainer,
        servableState: PrefetchServableState
    ) -> PrefetchPotentialCandidateCollectResult {
        if servableState == .notServable {
            return .kUnavailableNotServable
        }
        if servableState == .shouldBlockUntilEligibilityGot {
            return .kUnavailableNavigationIsNotPrerenderAndPrefetchEligibilityNotGotYet
        }
        if container.isDecoy {
            return .kUnavailablePrefetchIsDecoy
        }
        if container.status == .kPrefetchNotUsedCookiesChanged {
            return .kUnavailablePrefetchStatusNotUsedCookiesChanged
        }
        return .kAvailable
    }
}

@MainActor
final class PrefetchService: PrefetchContainerObserver {
    static let shared = PrefetchService()

    private let documentManager = PrefetchDocumentManager()
    private lazy var scheduler: PrefetchScheduler = {
        let scheduler = PrefetchScheduler()
        scheduler.service = self
        return scheduler
    }()
    private let originProber = PrefetchOriginProber()

    private var inFlight: Set<PrefetchKey> = []
    private var tasks: [PrefetchKey: URLSessionTask] = [:]
    private var recentUnmatchedNavigatedKeys: [PrefetchKey] = []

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

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    var allPrefetches: [PrefetchKey: PrefetchContainer] {
        documentManager.allPrefetches
    }

    func baseURLWithoutQueryAndFragment(for url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.fragment = nil
        return components?.string ?? url.absoluteString
    }

    func isPrefetchDuplicate(url: URL, noVarySearchHint: NoVarySearchData?) -> Bool {
        let key = PrefetchKey(url: url)
        if documentManager.allPrefetches[key] != nil { return true }
        guard let noVarySearchHint else { return false }
        return documentManager.allPrefetches.values.contains { container in
            guard container.noVarySearchHint == noVarySearchHint else { return false }
            let candidateURL = container.currentHop?.url ?? container.key.url
            return noVarySearchHint.areEquivalent(candidateURL, url)
        }
    }

    func addRecentUnmatchedNavigatedKey(_ key: PrefetchKey) {
        recentUnmatchedNavigatedKeys.removeAll { $0 == key }
        recentUnmatchedNavigatedKeys.append(key)
        if recentUnmatchedNavigatedKeys.count > 10 {
            recentUnmatchedNavigatedKeys.removeFirst(recentUnmatchedNavigatedKeys.count - 10)
        }
        maybeSetPrefetchMatchMissedTime(for: key)
    }

    private func maybeSetPrefetchMatchMissedTime(for key: PrefetchKey) {
        documentManager.allPrefetches[key]?.lastMatchMissedAt = Date()
    }

    func evictPrefetchesForBrowsingDataRemoval(matching isMatch: (URL) -> Bool) {
        for container in Array(documentManager.allPrefetches.values) where isMatch(container.key.url) {
            container.status = .kPrefetchEvictedAfterBrowsingDataRemoved
            documentManager.onWillBeDestroyed(container)
            scheduler.removeAndProgress(container)
        }
    }

    func cancelUnrelatedPrefetchForNavigation() {
        let now = Date()
        for container in Array(documentManager.allPrefetches.values) {
            let servable = container.servableState(
                now: now,
                cacheableDuration: PrefetchParams.cacheableDuration
            ) == .servable
            guard !servable else { continue }
            tasks[container.key]?.cancel()
            tasks[container.key] = nil
            inFlight.remove(container.key)
            container.status = .kPrefetchNotFinishedInTime
            documentManager.markFailedOrDiscarded(container.key)
            documentManager.onWillBeDestroyed(container)
            scheduler.removeAndProgress(container)
        }
    }

    func bumpPriorityAheadOfImminentNavigation(for url: URL) {
        let key = PrefetchKey(url: url)
        guard let container = documentManager.allPrefetches[key] else { return }
        guard container.schedulerPriority.rawValue < PrefetchSchedulerPriority.burstAheadOfImminentNavigation.rawValue else { return }
        container.schedulerPriority = .burstAheadOfImminentNavigation
        scheduler.notifyAttributeMightChangedAndProgress(container)
    }

    private func checkEligibility(for url: URL, isCrossOrigin: Bool) -> PreloadingEligibility {
        guard url.scheme?.lowercased() == "https" else { return .kSchemeIsNotHttps }
        guard ProcessInfo.processInfo.isLowPowerModeEnabled == false else { return .kBatterySaverEnabled }
        if isCrossOrigin, HTTPCookieStorage.shared.cookies(for: url)?.isEmpty == false {
            return .kPrefetchProxyNotAvailable
        }
        return .kEligible
    }

    private func sendDecoyRequestIfNeeded(for url: URL, eligibility: PreloadingEligibility) {
        guard url.scheme?.lowercased() == "https" else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = PrefetchParams.timeoutDuration
        let task = URLSession.shared.dataTask(with: request) { _, _, _ in }
        task.resume()
    }

    func prefetch(
        _ urls: [URL],
        eagerness: SpeculationEagerness = .eager,
        noVarySearchHint: NoVarySearchData? = nil,
        plannedMaxPreloadingType: PreloadingType = .kPrefetch,
        networkIsolationKey: NetworkIsolationKey? = nil,
        isCrossOrigin: Bool = false
    ) {
        Task { @MainActor in
            await self.originProber.runCanaryChecksIfNeeded()
        }

        for url in urls {
            guard !isPrefetchDuplicate(url: url, noVarySearchHint: noVarySearchHint) else { continue }
            let eligibility = checkEligibility(for: url, isCrossOrigin: isCrossOrigin)
            guard eligibility == .kEligible else {
                sendDecoyRequestIfNeeded(for: url, eligibility: eligibility)
                continue
            }
            let key = PrefetchKey(url: url, networkIsolationKey: networkIsolationKey)
            guard documentManager.allPrefetches[key] == nil, !inFlight.contains(key) else { continue }

            let container = PrefetchContainer(
                key: key,
                eagerness: eagerness,
                noVarySearchHint: noVarySearchHint
            )
            container.initialEligibility = eligibility
            container.addObserver(self)
            container.gotInitialEligibility()
            if isCrossOrigin {
                container.currentHop?.isIsolatedNetworkContextRequired = true
            }
            let pipelineInfo = PreloadPipelineInfo(plannedMaxPreloadingType: plannedMaxPreloadingType)
            pipelineInfo.setPrefetchEligibility(eligibility)
            container.pipelineInfo = pipelineInfo
            switch eagerness {
            case .immediate:
                container.schedulerPriority = .burstForPrefetchPriority
            case .eager:
                container.schedulerPriority = .highAheadOfPrerender
            case .moderate, .conservative:
                container.schedulerPriority = .base
            }
            if plannedMaxPreloadingType == .kPrerender || plannedMaxPreloadingType == .kPrerenderUntilScript,
               container.schedulerPriority.rawValue < PrefetchSchedulerPriority.highAheadOfPrerender.rawValue {
                container.schedulerPriority = .highAheadOfPrerender
            }
            let decision = documentManager.canPrefetchNow(container)
            guard decision.canPrefetch else {
                container.status = .kPrefetchFailedPerPageLimitExceeded
                documentManager.markFailedOrDiscarded(key)
                continue
            }
            if let evicted = decision.evict, let evictedContainer = documentManager.allPrefetches[evicted] {
                documentManager.evict(evicted)
                scheduler.removeAndProgress(evictedContainer)
            }

            documentManager.insert(container)
            scheduler.pushAndProgress(container)
        }
    }

    @discardableResult
    func prefetchWithSpeculationRules(
        _ urls: [URL],
        predictor: PreloadingPredictor = .embedder,
        plannedMaxPreloadingType: PreloadingType = .kPrefetch,
        networkIsolationKey: NetworkIsolationKey? = nil,
        isCrossOrigin: Bool = false
    ) -> [PreloadingAttempt] {
        var results: [PreloadingAttempt] = []
        for url in urls {
            let resolvedKey = networkIsolationKey ?? NetworkIsolationKey(url: url)
            let decision = PreloadingDecider.shared.decide(
                url: url,
                predictor: predictor,
                plannedMaxPreloadingType: plannedMaxPreloadingType,
                networkIsolationKey: resolvedKey,
                isCrossOrigin: isCrossOrigin
            )
            if let attempt = decision.attempt {
                results.append(attempt)
            }
            guard decision.allowed else { continue }
            prefetch(
                [url],
                eagerness: decision.eagerness,
                plannedMaxPreloadingType: plannedMaxPreloadingType,
                networkIsolationKey: resolvedKey,
                isCrossOrigin: isCrossOrigin
            )
        }
        return results
    }

    func startSinglePrefetch(_ container: PrefetchContainer) {       guard !inFlight.contains(container.key) else { return }
        inFlight.insert(container.key)
        container.loadState = .eligible
        container.loadState = .started

        var request = URLRequest(url: container.key.url)
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.networkServiceType = .background
        request.timeoutInterval = PrefetchParams.timeoutDuration

        let session: URLSession
        if container.currentHop?.isIsolatedNetworkContextRequired == true {
            let context = PrefetchIsolatedNetworkContext()
            container.currentHop?.isolatedNetworkContext = context
            session = context.session
        } else {
            session = .shared
        }

        let task = session.dataTask(with: request) { data, response, error in
            Task { @MainActor in
                self.finishLoading(container, data: data, response: response, error: error)
            }
        }
        tasks[container.key] = task
        task.resume()
    }

    func take(_ url: URL) -> String? {
        let navigationKey = PrefetchKey(url: url)
        let now = Date()
        var candidates: [PrefetchContainer] = []

        if let exact = documentManager.allPrefetches[navigationKey],
           exact.servableState(now: now, cacheableDuration: PrefetchParams.cacheableDuration) == .servable {
            candidates.append(exact)
        }

        let baseURL = baseURLWithoutQueryAndFragment(for: navigationKey.url)
        for (key, container) in documentManager.allPrefetches {
            guard key != navigationKey, key.nonURLPartIsSame(navigationKey) else { continue }
            let currentURL = container.currentHop?.url ?? container.key.url
            guard currentURL.absoluteString.hasPrefix(baseURL) else { continue }
            guard baseURLWithoutQueryAndFragment(for: currentURL) == baseURL else { continue }
            let matchType = PrefetchURLInterceptor.matchType(for: container, navigationURL: url)
            guard matchType == .exact || matchType == .noVarySearchHeader else { continue }
            guard container.servableState(now: now, cacheableDuration: PrefetchParams.cacheableDuration) == .servable else { continue }
            candidates.append(container)
        }

        for container in candidates {
            let handle = PrefetchServingHandle(container)
            guard !handle.haveDefaultContextCookiesChanged() else {
                container.status = .kPrefetchNotUsedCookiesChanged
                continue
            }
            guard handle.doesCurrentURLToServeMatch(url) else { continue }
            if handle.isIsolatedNetworkContextRequiredToServe(), handle.copyIsolatedCookies() {
                continue
            }
            return consume(container, handle: handle)
        }
        addRecentUnmatchedNavigatedKey(navigationKey)
        return nil
    }

    func resolve(_ url: URL) async -> String? {
        let matched = await PrefetchMatchResolver.findPrefetchResult(in: self, for: url)
        guard matched.result == .kServed, let handle = matched.handle else {
            addRecentUnmatchedNavigatedKey(PrefetchKey(url: url))
            return nil
        }
        guard let container = handle.container else {
            addRecentUnmatchedNavigatedKey(PrefetchKey(url: url))
            return nil
        }

        let validation = await handle.validateForServing(prober: originProber)
        guard validation == .kServed else {
            switch validation {
            case .kNotServedCookiesChanged:
                container.status = .kPrefetchNotUsedCookiesChanged
            case .kNotServedIneligiblePrefetch:
                container.status = .kPrefetchNotUsedProbeFailed
            case .kNotServedLoadFailed:
                container.status = .kPrefetchFailedNetError
            default:
                break
            }
            addRecentUnmatchedNavigatedKey(PrefetchKey(url: url))
            return nil
        }
        return consume(container, handle: handle)
    }

    func clear() {
        for task in tasks.values {
            task.cancel()
        }
        tasks.removeAll()
        inFlight.removeAll()
        recentUnmatchedNavigatedKeys.removeAll()
        for container in documentManager.allPrefetches.values {
            for hop in container.redirectChain {
                hop.isolatedNetworkContext?.closeIdleConnections()
            }
        }
        scheduler.reset()
        documentManager.removeAll()
        PrerenderWarmer.shared.cancel()
    }

    func onWillBeDestroyed(_ container: PrefetchContainer) {
        tasks[container.key]?.cancel()
        tasks[container.key] = nil
        inFlight.remove(container.key)
        scheduler.removeAndProgress(container)
    }

    func onGotInitialEligibility(_ container: PrefetchContainer) {
        container.pipelineInfo?.setPrefetchEligibility(container.initialEligibility)
    }

    func onDeterminedHead(_ container: PrefetchContainer) {
        guard let head = container.responseHead else { return }
        container.currentHop?.responseReader.head = head
    }

    func onPrefetchCompletedOrFailed(_ container: PrefetchContainer) {
        guard let status = container.status else { return }
        container.pipelineInfo?.setPrefetchStatus(status)
    }

    func onPrefetchStale(_ container: PrefetchContainer) {
        container.status = .kPrefetchIsStale
    }

    private func consume(_ container: PrefetchContainer, handle: PrefetchServingHandle) -> String? {
        guard let html = handle.createRequestBody(), !html.isEmpty else { return nil }
        container.status = .kPrefetchResponseUsed
        documentManager.onWillBeDestroyed(container)
        scheduler.removeAndProgress(container)
        return html
    }

    private func finishLoading(_ container: PrefetchContainer, data: Data?, response: URLResponse?, error: Error?) {
        tasks[container.key] = nil
        inFlight.remove(container.key)
        scheduler.removeAndProgress(container)

        if let error {
            fail(container, status: .kPrefetchFailedNetError, error: error)
            return
        }
        guard let http = response as? HTTPURLResponse else {
            fail(container, status: .kPrefetchFailedNetError, error: nil)
            return
        }

        let finalURL = http.url ?? container.key.url
        container.responseHead = http
        container.currentHop?.isolatedNetworkContext?.storeCookies(from: http, for: finalURL)
        guard (200...299).contains(http.statusCode) else {
            fail(container, status: .kPrefetchFailedNon2XX, error: nil)
            return
        }

        let contentType = (http.allHeaderFields["Content-Type"] as? String ?? "").lowercased()
        guard contentType.contains("text/html") || contentType.contains("application/xhtml+xml") else {
            fail(container, status: .kPrefetchFailedMIMENotSupported, error: nil)
            return
        }
        guard let data, !data.isEmpty, data.count <= PrefetchParams.mainframeBodyLengthLimit else {
            fail(container, status: .kPrefetchFailedMIMENotSupported, error: nil)
            return
        }

        if finalURL != container.key.url {
            container.addRedirectHop(finalURL)
        }
        guard let reader = container.currentHop?.responseReader else {
            fail(container, status: .kPrefetchFailedInvalidRedirect, error: nil)
            return
        }

        container.noVarySearchHeader = NoVarySearchData.parse(http.allHeaderFields["No-Vary-Search"] as? String)
        reader.head = http
        reader.configureCookieIndices(
            http.allHeaderFields["Cookie-Indices"] as? String,
            vary: http.allHeaderFields["Vary"] as? String,
            url: finalURL
        )
        reader.loadState = .responseReceived
        container.determinedHead()
        reader.body = data
        reader.tee.write(data)
        reader.tee.finish()
        reader.responseCompleteTime = Date()
        reader.loadState = .completed
        container.loadState = .determinedHead
        container.loadState = .completed
        container.status = .kPrefetchSuccessful
        container.completedAt = Date()
        container.completedOrFailed()
        container.pipelineInfo?.setPrefetchStatus(.kPrefetchSuccessful)
        documentManager.onPrefetchCompletedOrFailed(container)
        scheduleExpiration(for: container)

        if let type = container.pipelineInfo?.plannedMaxPreloadingType,
           type == .kPrerender || type == .kPrerenderUntilScript,
           let html = String(data: data, encoding: .utf8) {
            PrerenderWarmer.shared.warm(
                url: finalURL,
                html: html,
                pipelineInfo: container.pipelineInfo
            )
        }
    }

    private func fail(_ container: PrefetchContainer, status: PrefetchStatus, error: Error?) {
        container.status = status
        container.lastError = error
        container.completedOrFailed()
        container.currentHop?.responseReader.loadState = container.responseHead == nil ? .failed : .failedResponseReceived
        container.loadState = container.responseHead == nil ? .failed : .failedDeterminedHead
        documentManager.markFailedOrDiscarded(container.key)
        documentManager.onWillBeDestroyed(container)
    }

    private func scheduleExpiration(for container: PrefetchContainer) {
        DispatchQueue.main.asyncAfter(deadline: .now() + PrefetchParams.containerLifetime) { [weak self] in
            guard let self else { return }
            guard self.allPrefetches[container.key] === container else { return }
            container.stale()
            self.documentManager.onWillBeDestroyed(container)
        }
    }
}
