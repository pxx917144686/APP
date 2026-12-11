import Foundation
import OrderedCollections
import os

private let lruSwapGate = OSAllocatedUnfairLock<UInt8>(initialState: 0)

final class LRUCache<Key: Hashable, Value>: @unchecked Sendable {
    static var noAutoEvict: Int? { nil }

    private struct State {
        var storage: OrderedDictionary<Key, Value> = [:]
        var limit: Int?
    }

    private let state: OSAllocatedUnfairLock<State>

    init(maxSize: Int?) {
        state = OSAllocatedUnfairLock(initialState: State(limit: maxSize))
    }

    convenience init(capacity: Int = 100) {
        self.init(maxSize: capacity)
    }

    var maxSize: Int? {
        state.withLock { $0.limit }
    }

    var count: Int {
        state.withLock { $0.storage.count }
    }

    var isEmpty: Bool {
        state.withLock { $0.storage.isEmpty }
    }

    func updateMaxSize(_ newMaxSize: Int?) {
        state.withLock { s in
            s.limit = newMaxSize
            if let newMaxSize {
                shrink(&s.storage, to: newMaxSize)
            }
        }
    }

    @discardableResult
    func put(_ value: Value, forKey key: Key) -> Bool {
        state.withLock { s in
            s.storage.removeValue(forKey: key)
            if let limit = s.limit {
                guard limit > 0 else { return false }
                shrink(&s.storage, to: limit - 1)
            }
            s.storage[key] = value
            return true
        }
    }

    func get(_ key: Key) -> Value? {
        state.withLock { s in
            guard let value = s.storage.removeValue(forKey: key) else { return nil }
            s.storage[key] = value
            return value
        }
    }

    func peek(_ key: Key) -> Value? {
        state.withLock { $0.storage[key] }
    }

    @discardableResult
    func erase(_ key: Key) -> Value? {
        state.withLock { $0.storage.removeValue(forKey: key) }
    }

    func shrinkToSize(_ newSize: Int) {
        state.withLock { s in
            shrink(&s.storage, to: newSize)
        }
    }

    func clear() {
        state.withLock { $0.storage.removeAll() }
    }

    func swap(with other: LRUCache<Key, Value>) {
        guard other !== self else { return }
        lruSwapGate.withLock { _ in
            let mine = state.withLock { $0 }
            let theirs = other.state.withLock { $0 }
            state.withLock { $0 = theirs }
            other.state.withLock { $0 = mine }
        }
    }

    var entriesMostRecentFirst: [(key: Key, value: Value)] {
        state.withLock { $0.storage.elements.reversed().map { ($0.key, $0.value) } }
    }

    var entriesLeastRecentFirst: [(key: Key, value: Value)] {
        state.withLock { $0.storage.elements.map { ($0.key, $0.value) } }
    }

    var keysMostRecentFirst: [Key] {
        entriesMostRecentFirst.map(\.key)
    }

    subscript(key: Key) -> Value? {
        get { get(key) }
        set {
            if let newValue {
                put(newValue, forKey: key)
            } else {
                erase(key)
            }
        }
    }

    func value(forKey key: Key) -> Value? {
        get(key)
    }

    @discardableResult
    func setValue(_ value: Value, forKey key: Key) -> Bool {
        put(value, forKey: key)
    }

    @discardableResult
    func removeValue(forKey key: Key) -> Value? {
        erase(key)
    }

    func removeAll() {
        clear()
    }

    private func shrink(_ storage: inout OrderedDictionary<Key, Value>, to newSize: Int) {
        let target = Swift.max(newSize, 0)
        while storage.count > target, !storage.isEmpty {
            storage.removeFirst()
        }
    }
}
