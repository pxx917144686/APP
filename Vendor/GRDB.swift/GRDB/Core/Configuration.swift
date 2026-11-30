
#if GRDBCIPHER 
import SQLCipher
#elseif GRDBFRAMEWORK 
import SQLite3
#elseif GRDBCUSTOMSQLITE 
#elseif SQLCipher
import SQLCipher
#else 
import GRDBSQLite
#endif

#if !canImport(Darwin)
@preconcurrency
#endif
import Dispatch
import Foundation

public struct Configuration: Sendable {
    
    
    
    
    
    
    
    
    public var foreignKeysEnabled = true
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var readonly = false
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var label: String?
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var acceptsDoubleQuotedStringLiterals = false
    
    
    
    
    
    
    
    
    
    
    
    public var observesSuspensionNotifications = false
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var publicStatementArguments = false
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var transactionClock: any TransactionClock = .default
    
    
    
    private var setups: [@Sendable (Database) throws -> Void] = []
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public mutating func prepareDatabase(_ setup: @escaping @Sendable (Database) throws -> Void) {
        setups.append(setup)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var allowsUnsafeTransactions = false
    
    
    
    
    
    
    
    public enum JournalModeConfiguration: Sendable {
        
        
        
        
        case `default`
        
        
        
        case wal
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var journalMode = JournalModeConfiguration.default
    
    
    
    
    
    
    
    
    public var busyMode: Database.BusyMode = .immediateError
    
    
    
    var readonlyBusyMode: Database.BusyMode?
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var maximumReaderCount: Int = 5
    
    
    
    
    
    
    public var qos: DispatchQoS = .userInitiated
    
    
    public var readQoS: DispatchQoS {
        targetQueue?.qos ?? self.qos
    }
    
    
    public var writeQoS: DispatchQoS {
        writeTargetQueue?.qos ?? targetQueue?.qos ?? self.qos
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var targetQueue: DispatchQueue?
    
    
    
    
    
    
    
    public var writeTargetQueue: DispatchQueue?

#if os(iOS)
    
    
    
    
    
    public var automaticMemoryManagement = true
#endif
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var persistentReadOnlyConnections = false
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var schemaSource: (any DatabaseSchemaSource)?
    
    
    
    
    public init() { }
    
    
    
    
    
    
    
    
    var threadingMode = Database.ThreadingMode.default
    
    private(set) var SQLiteConnectionDidOpen: (@Sendable () -> Void)?
    private(set) var SQLiteConnectionWillClose: (@Sendable (SQLiteConnection) -> Void)?
    private(set) var SQLiteConnectionDidClose: (@Sendable () -> Void)?
    
    
    mutating func onConnectionDidOpen(_ callback: @escaping @Sendable () -> Void) {
        SQLiteConnectionDidOpen = callback
    }
    
    
    mutating func onConnectionWillClose(_ callback: @escaping @Sendable (SQLiteConnection) -> Void) {
        SQLiteConnectionWillClose = callback
    }
    
    
    mutating func onConnectionDidClose(_ callback: @escaping @Sendable () -> Void) {
        SQLiteConnectionDidClose = callback
    }
    
    var SQLiteOpenFlags: CInt {
        var flags = readonly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE)
        if sqlite3_libversion_number() >= 3037000 {
            flags |= 0x02000000 
        }
        return threadingMode.SQLiteOpenFlags | flags
    }
    
    func setUp(_ db: Database) throws {
        for f in setups {
            try f(db)
        }
    }
    
    func identifier(defaultLabel: String, purpose: String? = nil) -> String {
        (self.label ?? defaultLabel) + (purpose.map { "." + $0 } ?? "")
    }
    
    
    
    func makeWriterDispatchQueue(label: String) -> DispatchQueue {
        if let targetQueue = writeTargetQueue ?? targetQueue {
            return DispatchQueue(label: label, target: targetQueue)
        } else {
            return DispatchQueue(label: label, qos: qos)
        }
    }
    
    
    
    func makeReaderDispatchQueue(label: String) -> DispatchQueue {
        if let targetQueue {
            return DispatchQueue(label: label, target: targetQueue)
        } else {
            return DispatchQueue(label: label, qos: qos)
        }
    }
}
