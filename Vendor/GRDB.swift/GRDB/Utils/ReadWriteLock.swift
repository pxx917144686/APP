import Dispatch



final class ReadWriteLock<T> {
    private var _value: T
    private var queue: DispatchQueue
    
    init(_ value: T) {
        _value = value
        queue = DispatchQueue(label: "GRDB.ReadWriteLock", attributes: [.concurrent])
    }
    
    
    func read<U>(_ body: (T) throws -> U) rethrows -> U {
        try queue.sync {
            try body(_value)
        }
    }
    
    
    
    
    func withLock<U>(_ body: (inout T) throws -> U) rethrows -> U {
        try queue.sync(flags: [.barrier]) {
            try body(&_value)
        }
    }
}


extension ReadWriteLock: @unchecked Sendable where T: Sendable { }
