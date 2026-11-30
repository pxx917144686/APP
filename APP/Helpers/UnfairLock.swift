import Foundation
import os

final class UnfairLock {
    private let storage = OSAllocatedUnfairLock()

    func lock() {
        storage.lock()
    }

    func unlock() {
        storage.unlock()
    }

    func withLock<R>(_ body: () throws -> R) rethrows -> R {
        storage.lock()
        defer { storage.unlock() }
        return try body()
    }
}

final class UnfairLockedBox<Value> {
    private let storage: OSAllocatedUnfairLock<Value>

    init(_ value: Value) {
        storage = OSAllocatedUnfairLock(initialState: value)
    }

    func withLock<R>(_ body: @Sendable (inout Value) throws -> R) rethrows -> R {
        try storage.withLock(body)
    }

    var value: Value {
        storage.withLock { $0 }
    }
}
