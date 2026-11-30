import Foundation











public protocol TransactionClock: Sendable {
    
    
    
    
    
    
    
    
    
    func now(_ db: Database) throws -> Date
}

extension TransactionClock where Self == DefaultTransactionClock {
    
    public static var `default`: Self { DefaultTransactionClock() }
}

extension TransactionClock where Self == CustomTransactionClock {
    
    
    
    
    
    
    
    public static func custom(_ now: @escaping @Sendable (Database) throws -> Date) -> Self {
        CustomTransactionClock(now)
    }
}


public struct DefaultTransactionClock: TransactionClock {
    
    public func now(_ db: Database) throws -> Date {
        
        
        Date()
    }
}


public struct CustomTransactionClock: TransactionClock {
    let _now: @Sendable (Database) throws -> Date
    
    public init(_ now: @escaping @Sendable (Database) throws -> Date) {
        self._now = now
    }
    
    public func now(_ db: Database) throws -> Date {
        try _now(db)
    }
}
