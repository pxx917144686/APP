import Foundation
import OrderedCollections

final class LRUCache<Key: Hashable, Value> {
    static var noAutoEvict: Int? { nil }

    private let lock = NSLock()
    private var storage: OrderedDictionary<Key, Value> = [:]
    private var limit: Int?

    init(maxSize: Int?) {
        limit = maxSize
    }

    convenience init(capacity: Int = 100) {
        self.init(maxSize: capacity)
    }

    var maxSize: Int? {
        lock.lock()
        defer { lock.unlock() }
        return limit
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.isEmpty
    }

    func updateMaxSize(_ newMaxSize: Int?) {
        lock.lock()
        defer { lock.unlock() }
        limit = newMaxSize
        shrinkLocked(to: newMaxSize ?? 0)
    }

    @discardableResult
    func put(_ value: Value, forKey key: Key) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key)
        if let limit {
            guard limit > 0 else { return false }
            shrinkLocked(to: limit - 1)
        }
        storage[key] = value
        return true
    }

    func get(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        guard let value = storage.removeValue(forKey: key) else { return nil }
        storage[key] = value
        return value
    }

    func peek(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    @discardableResult
    func erase(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        return storage.removeValue(forKey: key)
    }

    func shrinkToSize(_ newSize: Int) {
        lock.lock()
        defer { lock.unlock() }
        shrinkLocked(to: newSize)
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }

    func swap(with other: LRUCache<Key, Value>) {
        guard other !== self else { return }
        lock.lock()
        other.lock.lock()
        let carriedStorage = storage
        storage = other.storage
        other.storage = carriedStorage
        let carriedLimit = limit
        limit = other.limit
        other.limit = carriedLimit
        other.lock.unlock()
        lock.unlock()
    }

    var entriesMostRecentFirst: [(key: Key, value: Value)] {
        lock.lock()
        defer { lock.unlock() }
        return storage.elements.reversed().map { ($0.key, $0.value) }
    }

    var entriesLeastRecentFirst: [(key: Key, value: Value)] {
        lock.lock()
        defer { lock.unlock() }
        return storage.elements.map { ($0.key, $0.value) }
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

    private func shrinkLocked(to newSize: Int) {
        let target = Swift.max(newSize, 0)
        while storage.count > target, !storage.isEmpty {
            storage.removeFirst()
        }
    }
}
