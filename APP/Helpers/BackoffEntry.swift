import Foundation

struct BackoffPolicy {
    var numErrorsToIgnore: Int
    var initialDelayMs: Int64
    var multiplyFactor: Double
    var jitterFactor: Double
    var maximumBackoffMs: Int64
    var entryLifetimeMs: Int64
    var alwaysUseInitialDelay: Bool
}

extension BackoffPolicy {
    static let requestThrottler = BackoffPolicy(
        numErrorsToIgnore: 2,
        initialDelayMs: 20_000,
        multiplyFactor: 2,
        jitterFactor: 0.1,
        maximumBackoffMs: 200_000,
        entryLifetimeMs: -1,
        alwaysUseInitialDelay: false
    )

    static let canaryRetry = BackoffPolicy(
        numErrorsToIgnore: 0,
        initialDelayMs: 100,
        multiplyFactor: 2,
        jitterFactor: 0,
        maximumBackoffMs: 1_000,
        entryLifetimeMs: 86_400_000,
        alwaysUseInitialDelay: false
    )

    static let cacheRevalidation = BackoffPolicy(
        numErrorsToIgnore: 1,
        initialDelayMs: 1_000,
        multiplyFactor: 2,
        jitterFactor: 0.2,
        maximumBackoffMs: 30_000,
        entryLifetimeMs: 600_000,
        alwaysUseInitialDelay: false
    )
}

final class BackoffEntry {
    private let policy: BackoffPolicy
    private let clock: () -> TimeInterval
    private var exponentialBackoffReleaseTime: TimeInterval = 0
    private var failureCountValue = 0

    init(policy: BackoffPolicy, clock: (() -> TimeInterval)? = nil) {
        self.policy = policy
        self.clock = clock ?? { ProcessInfo.processInfo.systemUptime }
    }

    var failureCount: Int {
        failureCountValue
    }

    func informOfRequest(_ succeeded: Bool) {
        if succeeded {
            if failureCountValue > 0 {
                failureCountValue -= 1
            }
            var delay: TimeInterval = 0
            if policy.alwaysUseInitialDelay {
                delay = Double(policy.initialDelayMs) / 1000
            }
            exponentialBackoffReleaseTime = max(nowTicks + delay, exponentialBackoffReleaseTime)
        } else {
            failureCountValue += 1
            exponentialBackoffReleaseTime = calculateReleaseTime()
        }
    }

    var shouldRejectRequest: Bool {
        exponentialBackoffReleaseTime > nowTicks
    }

    var releaseTime: TimeInterval {
        exponentialBackoffReleaseTime
    }

    var timeUntilRelease: TimeInterval {
        let now = nowTicks
        if exponentialBackoffReleaseTime <= now { return 0 }
        return exponentialBackoffReleaseTime - now
    }

    func backoffDurationToReleaseTime(_ duration: TimeInterval) -> TimeInterval {
        let now = nowTicks
        let calculated = now + max(duration, 0)
        var maximum = Double(Int64.max) / 1_000_000
        if policy.maximumBackoffMs >= 0 {
            maximum = now + Double(policy.maximumBackoffMs) / 1000
        }
        guard calculated.isFinite else { return maximum }
        return min(calculated, maximum)
    }

    func setCustomReleaseTime(_ time: TimeInterval) {
        exponentialBackoffReleaseTime = time
    }

    var canDiscard: Bool {
        if policy.entryLifetimeMs == -1 { return false }
        let unusedSinceMs = Int64((nowTicks - exponentialBackoffReleaseTime) * 1000)
        if unusedSinceMs < 0 { return false }
        if failureCountValue > 0 {
            return unusedSinceMs >= max(policy.maximumBackoffMs, policy.entryLifetimeMs)
        }
        return unusedSinceMs >= policy.entryLifetimeMs
    }

    func reset() {
        failureCountValue = 0
        exponentialBackoffReleaseTime = 0
    }

    private var nowTicks: TimeInterval {
        clock()
    }

    private func calculateReleaseTime() -> TimeInterval {
        var effectiveFailureCount = max(failureCountValue - policy.numErrorsToIgnore, 0)
        if policy.alwaysUseInitialDelay {
            effectiveFailureCount += 1
        }
        if effectiveFailureCount == 0 {
            return max(nowTicks, exponentialBackoffReleaseTime)
        }

        var delayMs = Double(policy.initialDelayMs)
        delayMs *= pow(policy.multiplyFactor, Double(effectiveFailureCount - 1))
        delayMs -= Double.random(in: 0..<1) * policy.jitterFactor * delayMs

        let ceilingSeconds = Double(Int64.max) / 1_000_000
        if !delayMs.isFinite || delayMs >= ceilingSeconds * 1000 {
            return max(backoffDurationToReleaseTime(ceilingSeconds), exponentialBackoffReleaseTime)
        }

        let release = backoffDurationToReleaseTime(max(delayMs, 0) / 1000)
        return max(release, exponentialBackoffReleaseTime)
    }
}

final class BackoffEntryRegistry {
    private let policy: BackoffPolicy
    private let clock: (() -> TimeInterval)?
    private let lock = UnfairLock()
    private var entries: [String: BackoffEntry] = [:]

    init(policy: BackoffPolicy, clock: (() -> TimeInterval)? = nil) {
        self.policy = policy
        self.clock = clock
    }

    func shouldRejectRequest(for key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key] else { return false }
        return entry.shouldRejectRequest
    }

    func timeUntilRelease(for key: String) -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]?.timeUntilRelease ?? 0
    }

    func informResult(for key: String, succeeded: Bool) {
        lock.lock()
        defer { lock.unlock() }
        let entry = entryLocked(for: key)
        entry.informOfRequest(succeeded)
        if entry.canDiscard {
            entries[key] = nil
        }
    }

    func setCustomReleaseTime(for key: String, time: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        entryLocked(for: key).setCustomReleaseTime(time)
    }

    func reset(for key: String) {
        lock.lock()
        entries[key] = nil
        lock.unlock()
    }

    func purgeDiscardable() {
        lock.lock()
        defer { lock.unlock() }
        entries = entries.filter { !$0.value.canDiscard }
    }

    func clear() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    private func entryLocked(for key: String) -> BackoffEntry {
        if let existing = entries[key] { return existing }
        let entry = BackoffEntry(policy: policy, clock: clock)
        entries[key] = entry
        return entry
    }
}
