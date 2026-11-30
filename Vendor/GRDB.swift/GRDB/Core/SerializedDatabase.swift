import Foundation


final class SerializedDatabase {
    
    private let db: Database
    
    
    private let actor: DispatchQueueActor
    
    
    var configuration: Configuration { db.configuration }
    
    
    let path: String
    
    
    private let queue: DispatchQueue
    
    
    private var allowsUnsafeTransactions = false
    
    init(
        path: String,
        configuration: Configuration = Configuration(),
        defaultLabel: String,
        purpose: String? = nil)
    throws
    {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        var config = configuration
        config.threadingMode = .multiThread
        
        self.path = path
        let identifier = configuration.identifier(defaultLabel: defaultLabel, purpose: purpose)
        self.db = try Database(
            path: path,
            description: identifier,
            configuration: config)
        if config.readonly {
            self.queue = configuration.makeReaderDispatchQueue(label: identifier)
        } else {
            self.queue = configuration.makeWriterDispatchQueue(label: identifier)
        }
        self.actor = DispatchQueueActor(queue: queue)
        
        SchedulingWatchdog.allowDatabase(db, onQueue: queue)
        try queue.sync {
            do {
                try db.setUp()
            } catch {
                
                
                
                
                
                
                db.close_v2()
                throw error
            }
        }
    }
    
    deinit {
        
        reentrantSync { db in
            db.close_v2()
        }
    }
    
    
    
    
    
    
    
    
    
    func sync<T>(allowingLongLivedTransaction: Bool, _ body: (Database) throws -> T) rethrows -> T {
        try sync { db in
            self.allowsUnsafeTransactions = allowingLongLivedTransaction
            return try body(db)
        }
    }
    
    
    
    
    
    func sync<T>(_ block: (Database) throws -> T) rethrows -> T {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        guard let watchdog = SchedulingWatchdog.current else {
            
            return try queue.sync {
                defer { preconditionNoUnsafeTransactionLeft(db) }
                return try block(db)
            }
        }
        
        
        GRDBPrecondition(!watchdog.allows(db), "Database methods are not reentrant.")
        
        
        return try queue.sync {
            try SchedulingWatchdog.inheritingAllowedDatabases(watchdog.allowedDatabases) {
                defer { preconditionNoUnsafeTransactionLeft(db) }
                return try block(db)
            }
        }
    }
    
    
    
    
    
    
    
    
    
    func reentrantSync<T>(allowingLongLivedTransaction: Bool, _ body: (Database) throws -> T) rethrows -> T {
        try reentrantSync { db in
            self.allowsUnsafeTransactions = allowingLongLivedTransaction
            return try body(db)
        }
    }
    
    
    
    
    
    func reentrantSync<T>(_ block: (Database) throws -> T) rethrows -> T {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        guard let watchdog = SchedulingWatchdog.current else {
            
            return try queue.sync {
                
                
                if db.isInsideTransaction {
                    return try block(db)
                } else {
                    defer { preconditionNoUnsafeTransactionLeft(db) }
                    return try block(db)
                }
            }
        }
        
        
        if watchdog.allows(db) {
            
            
            if db.isInsideTransaction {
                return try block(db)
            } else {
                defer { preconditionNoUnsafeTransactionLeft(db) }
                return try block(db)
            }
        }
        
        
        return try queue.sync {
            try SchedulingWatchdog.inheritingAllowedDatabases(watchdog.allowedDatabases) {
                
                
                if db.isInsideTransaction {
                    return try block(db)
                } else {
                    defer { preconditionNoUnsafeTransactionLeft(db) }
                    return try block(db)
                }
            }
        }
    }
    
    
    func async(_ block: @escaping @Sendable (Database) -> Void) {
        queue.async {
            block(self.db)
            self.preconditionNoUnsafeTransactionLeft(self.db)
        }
    }
    
    
    var onValidQueue: Bool {
        SchedulingWatchdog.current?.allows(db) ?? false
    }
    
    
    
    
    func execute<T>(_ block: (Database) throws -> T) rethrows -> T {
        preconditionValidQueue()
        return try block(db)
    }
    
    
    func execute<T: Sendable>(
        _ block: @Sendable (Database) throws -> T
    ) async throws -> T {
        let cancelMutex = Mutex<(@Sendable () -> Void)?>(nil)
        return try await withTaskCancellationHandler {
            try await actor.execute {
                defer {
                    cancelMutex.store(nil)
                    db.uncancel()
                    preconditionNoUnsafeTransactionLeft(db)
                }
                cancelMutex.store(db.cancel)
                try Task.checkCancellation()
                return try block(db)
            }
        } onCancel: {
            cancelMutex.withLock { $0?() }
        }
    }
    
    func interrupt() {
        
        db.interrupt()
    }
    
    func suspend() {
        
        db.suspend()
    }
    
    func resume() {
        
        db.resume()
    }
    
    
    func preconditionValidQueue(
        _ message: @autoclosure() -> String = "Database was not used on the correct thread.",
        file: StaticString = #file,
        line: UInt = #line)
    {
        SchedulingWatchdog.preconditionValidQueue(db, message(), file: file, line: line)
    }
    
    
    private func preconditionNoUnsafeTransactionLeft(
        _ db: Database,
        _ message: @autoclosure() -> String = "A transaction has been left opened at the end of a database access",
        file: StaticString = #file,
        line: UInt = #line)
    {
        GRDBPrecondition(
            allowsUnsafeTransactions || configuration.allowsUnsafeTransactions || !db.isInsideTransaction,
            message(),
            file: file,
            line: line)
    }
}




extension SerializedDatabase: @unchecked Sendable { }
