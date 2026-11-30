import Foundation





final class Mutex<T> {
    private var _value: T
    private var lock = NSLock()
    
    init(_ value: T) {
        _value = value
    }

    
    
    
    func withLock<U>(_ body: (inout T) throws -> U) rethrows -> U {
        lock.lock()
        defer { lock.unlock() }
        return try body(&_value)
    }
}


extension Mutex {
    func load() -> T {
        withLock { $0 }
    }
    
    func store(_ value: T) {
        withLock { $0 = value }
    }
}

extension Mutex where T: Numeric {
    @discardableResult
    func increment() -> T {
        withLock { n in
            n += 1
            return n
        }
    }
    
    @discardableResult
    func decrement() -> T {
        withLock { n in
            n -= 1
            return n
        }
    }
}

extension Mutex: @unchecked Sendable where T: Sendable { }












final class UnsafeSendableMutex<T>: @unchecked Sendable {
    private var _value: T
    private var lock = NSLock()
    
    init(_ value: sending T) {
        _value = value
    }
    
    
    
    
    func withLock<U>(_ body: (inout T) throws -> U) rethrows -> U {
        lock.lock()
        defer { lock.unlock() }
        return try body(&_value)
    }
}
