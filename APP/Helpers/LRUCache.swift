import Foundation

final class LRUCache<Key: Hashable, Value> {
    private final class Node {
        let key: Key
        var value: Value
        var prev: Node?
        var next: Node?

        init(key: Key, value: Value) {
            self.key = key
            self.value = value
        }
    }

    static var noAutoEvict: Int? { nil }

    private let lock = NSLock()
    private var index: [Key: Node] = [:]
    private var mostRecent: Node?
    private var leastRecent: Node?
    private var baselineMaxSize: Int?

    init(maxSize: Int?) {
        baselineMaxSize = maxSize
    }

    convenience init(capacity: Int = 100) {
        self.init(maxSize: capacity)
    }

    var maxSize: Int? {
        lock.lock()
        defer { lock.unlock() }
        return baselineMaxSize
    }

    func updateMaxSize(_ newMaxSize: Int?) {
        lock.lock()
        baselineMaxSize = newMaxSize
        let limit = newMaxSize ?? 0
        shrinkToSizeLocked(limit)
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return index.count
    }

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return index.isEmpty
    }

    @discardableResult
    func put(_ value: Value, forKey key: Key) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let existing = index[key] {
            removeNodeLocked(existing)
            index[key] = nil
        }
        if let maxSize = baselineMaxSize {
            if maxSize == 0 { return false }
            shrinkToSizeLocked(maxSize - 1)
        }
        let node = Node(key: key, value: value)
        index[key] = node
        insertAtMostRecentLocked(node)
        return true
    }

    func get(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        guard let node = index[key] else { return nil }
        if mostRecent !== node {
            removeNodeLocked(node)
            insertAtMostRecentLocked(node)
        }
        return node.value
    }

    func peek(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        return index[key]?.value
    }

    @discardableResult
    func erase(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        guard let node = index[key] else { return nil }
        removeNodeLocked(node)
        index[key] = nil
        return node.value
    }

    func shrinkToSize(_ newSize: Int) {
        lock.lock()
        defer { lock.unlock() }
        shrinkToSizeLocked(newSize)
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        index.removeAll()
        mostRecent = nil
        leastRecent = nil
    }

    func swap(with other: LRUCache<Key, Value>) {
        guard other !== self else { return }
        lock.lock()
        other.lock.lock()
        (index, other.index) = (other.index, index)
        (mostRecent, other.mostRecent) = (other.mostRecent, mostRecent)
        (leastRecent, other.leastRecent) = (other.leastRecent, leastRecent)
        (baselineMaxSize, other.baselineMaxSize) = (other.baselineMaxSize, baselineMaxSize)
        other.lock.unlock()
        lock.unlock()
    }

    var entriesMostRecentFirst: [(key: Key, value: Value)] {
        lock.lock()
        defer { lock.unlock() }
        var result: [(key: Key, value: Value)] = []
        result.reserveCapacity(index.count)
        var cursor = mostRecent
        while let node = cursor {
            result.append((node.key, node.value))
            cursor = node.next
        }
        return result
    }

    var entriesLeastRecentFirst: [(key: Key, value: Value)] {
        lock.lock()
        defer { lock.unlock() }
        var result: [(key: Key, value: Value)] = []
        result.reserveCapacity(index.count)
        var cursor = leastRecent
        while let node = cursor {
            result.append((node.key, node.value))
            cursor = node.prev
        }
        return result
    }

    var keysMostRecentFirst: [Key] {
        entriesMostRecentFirst.map { $0.key }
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

    private func shrinkToSizeLocked(_ newSize: Int) {
        while index.count > max(newSize, 0), let tail = leastRecent {
            removeNodeLocked(tail)
            index[tail.key] = nil
        }
    }

    private func insertAtMostRecentLocked(_ node: Node) {
        node.prev = nil
        node.next = mostRecent
        mostRecent?.prev = node
        mostRecent = node
        if leastRecent == nil {
            leastRecent = node
        }
    }

    private func removeNodeLocked(_ node: Node) {
        node.prev?.next = node.next
        node.next?.prev = node.prev
        if mostRecent === node { mostRecent = node.next }
        if leastRecent === node { leastRecent = node.prev }
        node.prev = nil
        node.next = nil
    }
}
