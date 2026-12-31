import Foundation

enum PreloadingPredictor: String, CaseIterable {
    case viewportHeuristic = "ViewportHeuristicPredictor"
    case embedder = "EmbedderPredictor"
}

enum PreloadingTriggeringOutcome: String {
    case unspecified
    case failure
    case ready
    case triggered
    case running
    case success
    case notTriggeredUntilCommit
    case notTriggeredReady
}

enum PreloadingFailureReason: String {
    case unspecified
    case preloadingNotSupported
    case preloadingDisabled
    case holdback
    case memoryLimitExceeded
    case batterySaverEnabled
    case dataSaverEnabled
    case userHasCookies
    case duplicate
    case exceededLimits
    case invalidEagerness
    case crossOriginNotAllowed
}

struct PreloadingConfig {
    var enabledPredictors: Set<PreloadingPredictor> = Set(PreloadingPredictor.allCases)
    var holdback: [PreloadingPredictor: Double] = [:]
    var maxEagerness: [PreloadingType: SpeculationEagerness] = [:]
    var allowCrossOriginPrefetch = false
    var enabledPreloadingTypes: Set<PreloadingType> = [.kPreconnect, .kPrefetch, .kPrerender]

    func holdbackFraction(for predictor: PreloadingPredictor) -> Double {
        holdback[predictor] ?? 0
    }

    func eagernessCap(for type: PreloadingType) -> SpeculationEagerness {
        maxEagerness[type] ?? .immediate
    }

    static let `default` = PreloadingConfig()

    static func parse(_ json: Any?) -> PreloadingConfig {
        var config = PreloadingConfig.default
        guard let dictionary = json as? [String: Any] else { return config }

        if let holdback = dictionary["holdback"] as? [String: Double] {
            var map: [PreloadingPredictor: Double] = [:]
            for (name, fraction) in holdback {
                guard let predictor = PreloadingPredictor(rawValue: name) else { continue }
                map[predictor] = min(max(fraction, 0), 1)
            }
            config.holdback = map
        }

        if let enabled = dictionary["enabled_predictors"] as? [String] {
            let predictors = enabled.compactMap { PreloadingPredictor(rawValue: $0) }
            if !predictors.isEmpty {
                config.enabledPredictors = Set(predictors)
            }
        }

        if let maxEagerness = dictionary["max_eagerness"] as? [String: String] {
            var map: [PreloadingType: SpeculationEagerness] = [:]
            for (name, value) in maxEagerness {
                guard let type = PreloadingConfig.preloadingType(named: name),
                      let eagerness = SpeculationEagerness(rawValue: value) else { continue }
                map[type] = eagerness
            }
            config.maxEagerness = map
        }

        if let allowCrossOrigin = dictionary["allow_cross_origin_prefetch"] as? Bool {
            config.allowCrossOriginPrefetch = allowCrossOrigin
        }

        return config
    }

    static func preloadingType(named name: String) -> PreloadingType? {
        switch name {
        case "preconnect": return .kPreconnect
        case "prefetch": return .kPrefetch
        case "prerender": return .kPrerender
        case "no_state_prefetch": return .kNoStatePrefetch
        case "prerender_until_script": return .kPrerenderUntilScript
        default: return nil
        }
    }
}

final class PreloadingAttempt {
    let key: PrefetchKey
    let predictor: PreloadingPredictor
    let plannedMaxPreloadingType: PreloadingType
    private(set) var eagerness: SpeculationEagerness
    private(set) var outcome: PreloadingTriggeringOutcome = .unspecified
    private(set) var failureReason: PreloadingFailureReason?
    private(set) var createdAt = Date()
    private(set) var updatedAt = Date()
    private(set) var isLikelyNotTriggeredUntilCommit = false

    init(
        key: PrefetchKey,
        predictor: PreloadingPredictor,
        plannedMaxPreloadingType: PreloadingType,
        eagerness: SpeculationEagerness
    ) {
        self.key = key
        self.predictor = predictor
        self.plannedMaxPreloadingType = plannedMaxPreloadingType
        self.eagerness = eagerness
    }

    func setOutcome(_ outcome: PreloadingTriggeringOutcome) {
        guard self.outcome != .failure else { return }
        self.outcome = outcome
        updatedAt = Date()
    }

    func setFailure(_ reason: PreloadingFailureReason) {
        outcome = .failure
        failureReason = reason
        updatedAt = Date()
    }

    func setEagerness(_ eagerness: SpeculationEagerness) {
        self.eagerness = eagerness
        updatedAt = Date()
    }

    func markNotTriggeredUntilCommit() {
        isLikelyNotTriggeredUntilCommit = true
        setOutcome(.notTriggeredUntilCommit)
    }

    var isFailure: Bool { outcome == .failure }
}

@MainActor
final class PreloadingDecider {
    static let shared = PreloadingDecider()

    struct PreloadingDecision {
        let allowed: Bool
        let eagerness: SpeculationEagerness
        let failureReason: PreloadingFailureReason?
        let attempt: PreloadingAttempt?
    }

    private(set) var config = PreloadingConfig.default
    private let recentPredictions = LRUCache<PrefetchKey, Date>(maxSize: 256)
    private var attempts: [PrefetchKey: PreloadingAttempt] = [:]
    private let attemptCacheLimit = 512
    private let duplicateWindow: TimeInterval = 60

    private init() {}

    var attemptCount: Int { attempts.count }

    func setConfig(_ config: PreloadingConfig) {
        self.config = config
    }

    func attempt(for key: PrefetchKey) -> PreloadingAttempt? {
        attempts[key]
    }

    func decide(
        url: URL,
        predictor: PreloadingPredictor,
        requestedEagerness: SpeculationEagerness = .conservative,
        plannedMaxPreloadingType: PreloadingType = .kPrefetch,
        networkIsolationKey: NetworkIsolationKey,
        isCrossOrigin: Bool = false
    ) -> PreloadingDecision {
        let key = PrefetchKey(url: url, networkIsolationKey: networkIsolationKey)

        guard config.enabledPredictors.contains(predictor) else {
            return PreloadingDecision(
                allowed: false,
                eagerness: requestedEagerness,
                failureReason: .preloadingDisabled,
                attempt: nil
            )
        }
        guard config.enabledPreloadingTypes.contains(plannedMaxPreloadingType) else {
            return PreloadingDecision(
                allowed: false,
                eagerness: requestedEagerness,
                failureReason: .preloadingNotSupported,
                attempt: nil
            )
        }

        var eagerness = requestedEagerness

        if plannedMaxPreloadingType == .kPrefetch, isCrossOrigin, !config.allowCrossOriginPrefetch {
            let attempt = makeAttempt(
                key: key,
                predictor: predictor,
                type: plannedMaxPreloadingType,
                eagerness: eagerness
            )
            attempt.setFailure(.crossOriginNotAllowed)
            return PreloadingDecision(
                allowed: false,
                eagerness: eagerness,
                failureReason: .crossOriginNotAllowed,
                attempt: attempt
            )
        }

        let cap = config.eagernessCap(for: plannedMaxPreloadingType)
        if eagerness > cap {
            eagerness = cap
        }

        let fraction = config.holdbackFraction(for: predictor)
        if fraction > 0, Double.random(in: 0..<1) < fraction {
            let attempt = makeAttempt(
                key: key,
                predictor: predictor,
                type: plannedMaxPreloadingType,
                eagerness: eagerness
            )
            attempt.setFailure(.holdback)
            return PreloadingDecision(
                allowed: false,
                eagerness: eagerness,
                failureReason: .holdback,
                attempt: attempt
            )
        }

        if let lastPredicted = recentPredictions.get(key),
           Date().timeIntervalSince(lastPredicted) < duplicateWindow {
            let attempt = makeAttempt(
                key: key,
                predictor: predictor,
                type: plannedMaxPreloadingType,
                eagerness: eagerness
            )
            attempt.setFailure(.duplicate)
            return PreloadingDecision(
                allowed: false,
                eagerness: eagerness,
                failureReason: .duplicate,
                attempt: attempt
            )
        }

        recentPredictions.put(Date(), forKey: key)
        let attempt = makeAttempt(
            key: key,
            predictor: predictor,
            type: plannedMaxPreloadingType,
            eagerness: eagerness
        )
        attempt.setOutcome(.running)
        return PreloadingDecision(
            allowed: true,
            eagerness: eagerness,
            failureReason: nil,
            attempt: attempt
        )
    }

    func informOutcome(for key: PrefetchKey, outcome: PreloadingTriggeringOutcome) {
        guard let attempt = attempts[key] else { return }
        attempt.setOutcome(outcome)
    }

    func purgeFinishedAttempts() {
        let finished = attempts.filter {
            switch $0.value.outcome {
            case .success, .failure, .notTriggeredReady, .notTriggeredUntilCommit:
                return true
            default:
                return false
            }
        }
        for key in finished.keys {
            attempts[key] = nil
        }
    }

    private func makeAttempt(
        key: PrefetchKey,
        predictor: PreloadingPredictor,
        type: PreloadingType,
        eagerness: SpeculationEagerness
    ) -> PreloadingAttempt {
        if let existing = attempts[key] {
            existing.setEagerness(eagerness)
            return existing
        }
        let attempt = PreloadingAttempt(
            key: key,
            predictor: predictor,
            plannedMaxPreloadingType: type,
            eagerness: eagerness
        )
        attempts[key] = attempt
        // Nothing ever calls informOutcome/purgeFinishedAttempts, so without this cap
        // the dictionary grows once per decide() for the whole app lifetime.
        if attempts.count > attemptCacheLimit {
            let oldestKeys = attempts
                .sorted { $0.value.updatedAt < $1.value.updatedAt }
                .prefix(attempts.count - attemptCacheLimit)
                .map(\.key)
            for staleKey in oldestKeys {
                attempts[staleKey] = nil
            }
        }
        return attempt
    }
}
