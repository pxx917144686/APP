import Foundation

final class ProgressGate: @unchecked Sendable {
    private let lock = NSLock()
    private var lastEmit: TimeInterval = 0
    private let interval: TimeInterval

    init(interval: TimeInterval = 0.25) {
        self.interval = interval
    }

    func allow(final: Bool = false) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = CFAbsoluteTimeGetCurrent()
        if final || now - lastEmit >= interval {
            lastEmit = now
            return true
        }
        return false
    }
}
