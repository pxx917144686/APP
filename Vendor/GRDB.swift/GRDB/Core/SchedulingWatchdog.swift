#if !canImport(Darwin)
@preconcurrency
#endif
import Dispatch






















final class SchedulingWatchdog: @unchecked Sendable {
    
    
    
    private static let watchDogKey = DispatchSpecificKey<SchedulingWatchdog>()
    
    
    
    
    private(set) var allowedDatabases: [Database]
    
    var databaseObservationBroker: DatabaseObservationBroker?
    
    private init(allowedDatabase database: Database) {
        allowedDatabases = [database]
    }
    
    static func allowDatabase(_ database: Database, onQueue queue: DispatchQueue) {
        precondition(queue.getSpecific(key: watchDogKey) == nil)
        let watchdog = SchedulingWatchdog(allowedDatabase: database)
        queue.setSpecific(key: watchDogKey, value: watchdog)
    }
    
    
    static func inheritingAllowedDatabases<T>(
        _ allowedDatabases: [Database], execute body: () throws -> T
    ) rethrows -> T {
        let watchdog = current!
        let backup = watchdog.allowedDatabases
        watchdog.allowedDatabases.append(contentsOf: allowedDatabases)
        defer { watchdog.allowedDatabases = backup }
        return try body()
    }
    
    static func preconditionValidQueue(
        _ db: Database,
        _ message: @autoclosure() -> String = "Database was not used on the correct thread.",
        file: StaticString = #file,
        line: UInt = #line)
    {
        GRDBPrecondition(allows(db), message(), file: file, line: line)
    }
    
    
    
    static func allows(_ db: Database) -> Bool {
        current?.allows(db) ?? false
    }
    
    func allows(_ db: Database) -> Bool {
        allowedDatabases.contains { $0 === db }
    }
    
    static var current: SchedulingWatchdog? {
        DispatchQueue.getSpecific(key: watchDogKey)
    }
}
