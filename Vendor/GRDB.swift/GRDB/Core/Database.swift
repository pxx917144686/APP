
#if GRDBCIPHER 
import SQLCipher
#elseif GRDBFRAMEWORK 
import SQLite3
#elseif GRDBCUSTOMSQLITE 
#elseif SQLCipher
import SQLCipher
import GRDBSQLCipher
#else 
import GRDBSQLite
#endif

import Foundation


public typealias SQLiteConnection = OpaquePointer


typealias SQLiteValue = OpaquePointer

let SQLITE_TRANSIENT = unsafeBitCast(OpaquePointer(bitPattern: -1), to: sqlite3_destructor_type.self)



























































































































public final class Database: CustomStringConvertible, CustomDebugStringConvertible {
    
    
    
    
    
    
    
    
    
    public private(set) var sqliteConnection: SQLiteConnection?
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    nonisolated(unsafe) public static var logError: LogErrorFunction? {
        didSet {
            if logError != nil {
                _registerErrorLogCallback { (_, code, message) in
                    guard let logError = Database.logError else { return }
                    guard let message = message.map(String.init) else { return }
                    let resultCode = ResultCode(rawValue: code)
                    logError(resultCode, message)
                }
            } else {
                _registerErrorLogCallback(nil)
            }
        }
    }
    
    
    public let configuration: Configuration
    
    
    
    
    
    
    
    
    
    
    
    
    public internal(set) var schemaSource: (any DatabaseSchemaSource)?
    
    
    
    
    
    public let description: String
    
    public var debugDescription: String { "<Database: \(description)>" }
    
    
    
    
    
    
    
    
    
    public var lastInsertedRowID: Int64 {
        SchedulingWatchdog.preconditionValidQueue(self)
        return sqlite3_last_insert_rowid(sqliteConnection)
    }
    
    
    
    
    
    public var changesCount: Int {
        SchedulingWatchdog.preconditionValidQueue(self)
        return Int(sqlite3_changes(sqliteConnection))
    }
    
    
    
    
    
    
    public var totalChangesCount: Int {
        SchedulingWatchdog.preconditionValidQueue(self)
        return Int(sqlite3_total_changes(sqliteConnection))
    }
    
    
    
    
    
    
    public var isInsideTransaction: Bool {
        
        
        
        
        
        
        
        
        
        
        
        
        
        SchedulingWatchdog.preconditionValidQueue(self)
        if sqliteConnection == nil { return false } 
        return sqlite3_get_autocommit(sqliteConnection) == 0
    }
    
    
    public var lastErrorCode: ResultCode { ResultCode(rawValue: sqlite3_errcode(sqliteConnection)) }
    
    
    public var lastErrorMessage: String? { String(cString: sqlite3_errmsg(sqliteConnection)) }
    
    
    
    let path: String
    
    
    
    
    
    
    
    
    
    
    
    var lastSchemaVersion: Int32?
    
    
    var schemaCache = SchemaCache()
    
    
    
    
    lazy var internalStatementCache = StatementCache(database: self)
    
    
    lazy var publicStatementCache = StatementCache(database: self)
    
    
    
    
    lazy var authorizer = StatementAuthorizer(self)
    
    
    
    
    
    
    private(set) var observationBroker: DatabaseObservationBroker?
    
    
    static func sqliteCompileOptions() throws -> Set<String> {
        try DatabaseQueue().inDatabase {
            try Set(String.fetchCursor($0, sql: "PRAGMA COMPILE_OPTIONS"))
        }
    }
    
    
    
    
    
    
    
    
    
    
    @inline(__always)
    @inlinable
    public static var sqliteLibVersionNumber: CInt {
        sqlite3_libversion_number()
    }
    
    
    
    
    
    private(set) var isRecordingSelectedRegion = false
    
    
    
    var selectedRegion = DatabaseRegion()
    
    
    
    var journalModeCache: String?
    
    
    
    struct Suspension {
        
        
        var isSuspended: Bool
        
        
        var isCancelled: Bool
        
        
        var interruptsWhenCancelled: Bool
        
        func checkCancellation() throws {
            if isCancelled, interruptsWhenCancelled {
                throw CancellationError()
            }
        }
    }
    
    
    let suspensionMutex = Mutex(Suspension(
        isSuspended: false,
        isCancelled: false,
        interruptsWhenCancelled: true))
    
    
    
    
    var isInsideTransactionBlock = false
    
    enum AutocommitState {
        case off
        case on
    }
    
    
    
    
    
    
    
    var autocommitState = AutocommitState.on
    
    
    
    
    
    
    
    var transactionDateResult: Result<Date, Error>?
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var transactionDate: Date {
        get throws {
            SchedulingWatchdog.preconditionValidQueue(self)
            
            
            
            assert(isInsideTransaction || transactionDateResult == nil)
            
            if let transactionDateResult {
                return try transactionDateResult.get()
            } else {
                return try configuration.transactionClock.now(self)
            }
        }
    }
    
    
    
    
    private var busyCallback: BusyCallback?
    
    
    private var trace: ((TraceEvent) -> Void)?
    
    
    private var functions: [DatabaseFunction.ID: DatabaseFunction] = [:]
    
    
    private var collations: [DatabaseCollation.ID: DatabaseCollation] = [:]
    
    
    private var readOnlyDepth = 0
    
    
    
    init(
        path: String,
        description: String,
        configuration: Configuration) throws
    {
        self.sqliteConnection = try Database.openConnection(path: path, flags: configuration.SQLiteOpenFlags)
        self.description = description
        self.configuration = configuration
        self.schemaSource = configuration.schemaSource
        self.path = path
        
        
        
        if !configuration.readonly {
            observationBroker = DatabaseObservationBroker(self)
        }
    }
    
    deinit {
        assert(sqliteConnection == nil)
    }
    
    
    
    private static func openConnection(path: String, flags: CInt) throws -> SQLiteConnection {
        
        var sqliteConnection: SQLiteConnection?
        let code = sqlite3_open_v2(path, &sqliteConnection, flags, nil)
        guard code == SQLITE_OK else {
            
            
            
            
            
            
            
            
            
            
            
            let message = sqliteConnection.map { String(cString: sqlite3_errmsg($0)) }
            _ = sqlite3_close(sqliteConnection) 
            throw DatabaseError(resultCode: code, message: message)
        }
        guard let sqliteConnection else {
            throw DatabaseError(resultCode: .SQLITE_INTERNAL) 
        }
        return sqliteConnection
    }
    
    
    
    
    func setUp() throws {
        setupBusyMode()
        setupDoubleQuotedStringLiterals()
        try setupForeignKeys()
        setupDefaultFunctions()
        setupDefaultCollations()
        setupAuthorizer()
        observationBroker?.installCommitAndRollbackHooks()
        try activateExtendedCodes()
        
        #if SQLITE_HAS_CODEC
        try validateSQLCipher()
        #endif
        
        
        try configuration.setUp(self)
        
        try validateFormat()
        configuration.SQLiteConnectionDidOpen?()
    }
    
    
    func setUpWALMode() throws {
        let journalMode = try String.fetchOne(self, sql: "PRAGMA journal_mode = WAL")
        guard journalMode == "wal" else {
            throw DatabaseError(message: "could not activate WAL Mode at path: \(path)")
        }
        
        
        
        try execute(sql: "PRAGMA synchronous = NORMAL")
        
        
        
        
        
        
        
        
        
        
        
        let walPath = path + "-wal"
        if try FileManager.default.fileExists(atPath: walPath) == false
            || (URL(fileURLWithPath: walPath).resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) == 0
        {
            try inSavepoint {
                try execute(sql: """
                    CREATE TABLE grdb_issue_102 (id INTEGER PRIMARY KEY);
                    DROP TABLE grdb_issue_102;
                    """)
                return .commit
            }
        }
    }
    
    private func setupDoubleQuotedStringLiterals() {
        if configuration.acceptsDoubleQuotedStringLiterals {
            _enableDoubleQuotedStringLiterals(sqliteConnection)
        } else {
            _disableDoubleQuotedStringLiterals(sqliteConnection)
        }
    }
    
    private func setupForeignKeys() throws {
        
        if configuration.foreignKeysEnabled {
            try execute(sql: "PRAGMA foreign_keys = ON")
        }
    }
    
    private func setupBusyMode() {
        let busyMode = configuration.readonly
            ? configuration.readonlyBusyMode ?? configuration.busyMode
            : configuration.busyMode
        switch busyMode {
        case .immediateError:
            break
            
        case .timeout(let duration):
            let milliseconds = CInt(duration * 1000)
            sqlite3_busy_timeout(sqliteConnection, milliseconds)
            
        case .callback(let callback):
            busyCallback = callback
            let dbPointer = Unmanaged.passUnretained(self).toOpaque()
            sqlite3_busy_handler(
                sqliteConnection,
                { (dbPointer, numberOfTries) in
                    let db = Unmanaged<Database>.fromOpaque(dbPointer!).takeUnretainedValue()
                    let callback = db.busyCallback!
                    return callback(Int(numberOfTries)) ? 1 : 0
                },
                dbPointer)
        }
    }
    
    private func setupDefaultFunctions() {
        add(function: .capitalize)
        add(function: .lowercase)
        add(function: .uppercase)
        add(function: .localizedCapitalize)
        add(function: .localizedLowercase)
        add(function: .localizedUppercase)
    }
    
    private func setupDefaultCollations() {
        add(collation: .unicodeCompare)
        add(collation: .caseInsensitiveCompare)
        add(collation: .localizedCaseInsensitiveCompare)
        add(collation: .localizedCompare)
        add(collation: .localizedStandardCompare)
    }
    
    private func setupAuthorizer() {
        
        
        
        
        
        
        
        authorizer.register()
    }
    
    private func activateExtendedCodes() throws {
        if (configuration.SQLiteOpenFlags & 0x02000000 ) != 0 {
            
            return
        }
        let code = sqlite3_extended_result_codes(sqliteConnection, 1)
        guard code == SQLITE_OK else {
            throw DatabaseError(resultCode: code, message: String(cString: sqlite3_errmsg(sqliteConnection)))
        }
    }
    
    private func validateFormat() throws {
        
        
        
        
        
        try makeStatement(sql: "SELECT * FROM sqlite_master LIMIT 1").makeCursor().next()
    }
    
    
    
    
    
    func close() throws {
        SchedulingWatchdog.preconditionValidQueue(self)
        
        guard let sqliteConnection else {
            
            return
        }
        
        configuration.SQLiteConnectionWillClose?(sqliteConnection)
        
        
        
        internalStatementCache.clear()
        publicStatementCache.clear()
        
        
        
        
        
        
        let code = sqlite3_close(sqliteConnection)
        guard code == SQLITE_OK else {
            
            if let log = Self.logError {
                if ResultCode(rawValue: code).primaryResultCode == .SQLITE_BUSY {
                    
                    
                    var stmt: SQLiteStatement? = sqlite3_next_stmt(sqliteConnection, nil)
                    while stmt != nil {
                        log(ResultCode(rawValue: code), "unfinalized statement: \(String(cString: sqlite3_sql(stmt)))")
                        stmt = sqlite3_next_stmt(sqliteConnection, stmt)
                    }
                }
            }
            
            throw DatabaseError(resultCode: code, message: lastErrorMessage)
        }
        
        self.sqliteConnection = nil
        configuration.SQLiteConnectionDidClose?()
    }
    
    
    
    func close_v2() {
        SchedulingWatchdog.preconditionValidQueue(self)
        
        guard let sqliteConnection else {
            
            return
        }
        
        configuration.SQLiteConnectionWillClose?(sqliteConnection)
        
        
        
        internalStatementCache.clear()
        publicStatementCache.clear()
        
        
        
        
        
        
        
        
        
        
        
        let code = sqlite3_close_v2(sqliteConnection)
        if code != SQLITE_OK, let log = Self.logError {
            
            
            let message = String(cString: sqlite3_errmsg(sqliteConnection))
            log(ResultCode(rawValue: code), "could not close database: \(message)")
        }
        
        self.sqliteConnection = nil
        configuration.SQLiteConnectionDidClose?()
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var maximumStatementArgumentCount: Int {
        Int(sqlite3_limit(sqliteConnection, SQLITE_LIMIT_VARIABLE_NUMBER, -1))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func add(function: DatabaseFunction) {
        functions[function.id] = function
        function.install(in: self)
    }
    
    
    public func remove(function: DatabaseFunction) {
        functions.removeValue(forKey: function.id)
        function.uninstall(in: self)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func add(collation: DatabaseCollation) {
        collations[collation.id] = collation
        let collationPointer = Unmanaged.passUnretained(collation).toOpaque()
        let code = sqlite3_create_collation_v2(
            sqliteConnection,
            collation.name,
            SQLITE_UTF8,
            collationPointer,
            { (collationPointer, length1, buffer1, length2, buffer2) in
                let collation = Unmanaged<DatabaseCollation>.fromOpaque(collationPointer!).takeUnretainedValue()
                return collation.xCompare(length1, buffer1.unsafelyUnwrapped, length2, buffer2.unsafelyUnwrapped)
            }, nil)
        guard code == SQLITE_OK else {
            
            fatalError(DatabaseError(resultCode: code, message: lastErrorMessage))
        }
    }
    
    
    public func remove(collation: DatabaseCollation) {
        collations.removeValue(forKey: collation.id)
        sqlite3_create_collation_v2(
            sqliteConnection,
            collation.name,
            SQLITE_UTF8,
            nil, nil, nil)
    }
    
    
    
    
    func beginReadOnly() throws {
        if configuration.readonly { return }
        if readOnlyDepth == 0 {
            try internalCachedStatement(sql: "PRAGMA query_only = 1").execute()
        }
        readOnlyDepth += 1
    }
    
    
    func endReadOnly() throws {
        if configuration.readonly { return }
        readOnlyDepth -= 1
        assert(readOnlyDepth >= 0, "unbalanced endReadOnly()")
        if readOnlyDepth == 0 {
            
            
            
            
            
            
            
            try ignoringInterruption {
                try internalCachedStatement(sql: "PRAGMA query_only = 0").execute()
            }
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func readOnly<T>(_ value: () throws -> T) throws -> T {
        try beginReadOnly()
        return try throwingFirstError(
            execute: value,
            finally: endReadOnly)
    }
    
    
    
    var isReadOnly: Bool {
        readOnlyDepth > 0 || configuration.readonly
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func registerAccess(to region: @autoclosure () -> some DatabaseRegionConvertible) throws {
        if isRecordingSelectedRegion {
            try selectedRegion.formUnion(region().databaseRegion(self))
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func notifyChanges(in region: some DatabaseRegionConvertible) throws {
        
        
        
        
        if !isReadOnly, let observationBroker {
            let eventKinds = try region
                .databaseRegion(self)
                
                .canonicalTables(self)
                .impactfulEventKinds(self)
            
            try observationBroker.notifyChanges(withEventsOfKind: eventKinds)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func recordingSelection<T>(_ region: inout DatabaseRegion, _ block: () throws -> T) rethrows -> T {
        if region.isFullDatabase {
            return try block()
        }
        
        let oldFlag = self.isRecordingSelectedRegion
        let oldRegion = self.selectedRegion
        isRecordingSelectedRegion = true
        selectedRegion = DatabaseRegion()
        defer {
            region.formUnion(selectedRegion)
            isRecordingSelectedRegion = oldFlag
            if isRecordingSelectedRegion {
                selectedRegion = oldRegion.union(selectedRegion)
            } else {
                selectedRegion = oldRegion
            }
        }
        return try block()
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func trace(options: TracingOptions = .statement, _ trace: ((TraceEvent) -> Void)? = nil) {
        SchedulingWatchdog.preconditionValidQueue(self)
        self.trace = trace
        
        if options.isEmpty || trace == nil {
            sqlite3_trace_v2(sqliteConnection, 0, nil, nil)
            return
        }
        
        let dbPointer = Unmanaged.passUnretained(self).toOpaque()
        sqlite3_trace_v2(sqliteConnection, CUnsignedInt(bitPattern: options.rawValue), { (mask, dbPointer, p, x) in
            let db = Unmanaged<Database>.fromOpaque(dbPointer!).takeUnretainedValue()
            db.trace_v2(CInt(bitPattern: mask), p, x, sqlite3_expanded_sql)
            return SQLITE_OK
        }, dbPointer)
    }
    
    
    private func trace_v2(
        _ mask: CInt,
        _ p: UnsafeMutableRawPointer?,
        _ x: UnsafeMutableRawPointer?,
        _ sqlite3_expanded_sql: @escaping @convention(c) (OpaquePointer?) -> UnsafeMutablePointer<CChar>?)
    {
        guard let trace else { return }
        
        switch mask {
        case SQLITE_TRACE_STMT:
            if let sqliteStatement = p, let unexpandedSQL = x {
                let statement = TraceEvent.Statement(
                    sqliteStatement: OpaquePointer(sqliteStatement),
                    unexpandedSQL: UnsafePointer(unexpandedSQL.assumingMemoryBound(to: CChar.self)),
                    sqlite3_expanded_sql: sqlite3_expanded_sql,
                    publicStatementArguments: configuration.publicStatementArguments)
                trace(TraceEvent.statement(statement))
            }
        case SQLITE_TRACE_PROFILE:
            if let sqliteStatement = p, let durationP = x?.assumingMemoryBound(to: Int64.self) {
                let statement = TraceEvent.Statement(
                    sqliteStatement: OpaquePointer(sqliteStatement),
                    unexpandedSQL: nil,
                    sqlite3_expanded_sql: sqlite3_expanded_sql,
                    publicStatementArguments: configuration.publicStatementArguments)
                let duration = TimeInterval(durationP.pointee) / 1.0e9
                
                trace(TraceEvent.profile(statement: statement, duration: duration))
            }
        default:
            break
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @discardableResult
    public func checkpoint(_ kind: Database.CheckpointMode = .passive, on dbName: String? = "main") throws
    -> (walFrameCount: Int, checkpointedFrameCount: Int)
    {
        SchedulingWatchdog.preconditionValidQueue(self)
        var walFrameCount: CInt = -1
        var checkpointedFrameCount: CInt = -1
        let code = sqlite3_wal_checkpoint_v2(sqliteConnection, dbName, kind.rawValue,
                                             &walFrameCount, &checkpointedFrameCount)
        switch code {
        case SQLITE_OK:
            return (walFrameCount: Int(walFrameCount), checkpointedFrameCount: Int(checkpointedFrameCount))
        case SQLITE_MISUSE:
            throw DatabaseError(resultCode: code)
        default:
            throw DatabaseError(resultCode: code, message: lastErrorMessage)
        }
    }
    
    
    
    
    func interrupt() {
        if let sqliteConnection {
            sqlite3_interrupt(sqliteConnection)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static let suspendNotification = Notification.Name("GRDB.Database.Suspend")
    
    
    
    
    
    
    public static let resumeNotification = Notification.Name("GRDB.Database.Resume")
    
    
    
    
    
    
    
    
    
    
    
    
    
    func suspend() {
        let needsInterrupt = suspensionMutex.withLock { suspension in
            if suspension.isSuspended {
                return false
            }
            
            suspension.isSuspended = true
            return true
        }
        
        if needsInterrupt {
            
            
            
            
            
            
            
            
            interrupt()
        }
    }
    
    
    
    
    
    
    
    
    func resume() {
        suspensionMutex.withLock {
            $0.isSuspended = false
        }
    }
    
    
    
    
    var cancel: @Sendable () -> Void {
        
        struct Connection: @unchecked Sendable {
            var sqliteConnection: SQLiteConnection?
        }
        let connection = Connection(sqliteConnection: sqliteConnection)
        
        return { [suspensionMutex, connection] in
            let needsInterrupt = suspensionMutex.withLock { suspension in
                if suspension.isCancelled {
                    return false
                }
                
                suspension.isCancelled = true
                return suspension.interruptsWhenCancelled
            }
            
            if needsInterrupt {
                if let sqliteConnection = connection.sqliteConnection {
                    sqlite3_interrupt(sqliteConnection)
                }
            }
        }
    }
    
    
    func uncancel() {
        suspensionMutex.withLock {
            $0.isCancelled = false
        }
    }
    
    
    
    func ignoringCancellation<T>(_ value: () throws -> T) rethrows -> T {
        let previous = suspensionMutex.withLock {
            let previous = $0.interruptsWhenCancelled
            $0.interruptsWhenCancelled = false
            return previous
        }
        
        defer {
            suspensionMutex.withLock {
                $0.interruptsWhenCancelled = previous
            }
        }
        
        return try value()
    }
    
    
    
    func ignoringInterruption<T>(_ value: () throws -> T) rethrows -> T {
        do {
            return try value() 
        }
        catch is CancellationError,
              DatabaseError.SQLITE_INTERRUPT,
              DatabaseError.SQLITE_ABORT
        {
            
            
            
            
            
            
            
            
            resetAllPreparedStatements()
            
            
            return try value()
        }
    }
    
    
    private func journalMode() throws -> String {
        if let journalMode = journalModeCache {
            return journalMode
        }
        
        
        
        var statement: SQLiteStatement?
        let sql = "PRAGMA journal_mode"
        sqlite3_prepare_v2(sqliteConnection, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        sqlite3_step(statement)
        guard let cString = sqlite3_column_text(statement, 0) else {
            throw DatabaseError(resultCode: lastErrorCode, message: lastErrorMessage, sql: sql)
        }
        let journalMode = String(cString: cString)
        journalModeCache = journalMode
        return journalMode
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func checkForSuspensionViolation(from statement: Statement) throws {
        
        
        
        
        
        
        
        
        
        
        
        if statement.transactionEffect == .rollbackTransaction {
            return
        }
        
        
        if statement.transactionEffect == .commitTransaction && isReadOnly {
            return
        }
        
        
        
        if statement.isQueryOnlyPragma {
            return
        }
        
        
        enum Interrupt {
            case abort  
            case cancel 
        }
        
        let interrupt: Interrupt? = try suspensionMutex.withLock { suspension in
            
            
            if suspension.isCancelled, suspension.interruptsWhenCancelled {
                return .cancel
            }
            
            guard suspension.isSuspended else {
                return nil
            }
            
            if try journalMode() == "wal" && statement.isReadonly {
                
                
                
                
                
                
                
                return nil
            }
            
            if statement.releasesDatabaseLock {
                
                
                
                
                
                return nil
            }
            
            
            return .abort
        }
        
        switch interrupt {
        case nil:
            break
            
        case .cancel:
            throw CancellationError()
            
        case .abort:
            
            
            try? rollback()
            
            throw DatabaseError(
                resultCode: .SQLITE_ABORT,
                message: "Database is suspended",
                sql: statement.sql,
                arguments: statement.arguments,
                publicStatementArguments: configuration.publicStatementArguments)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func checkForAbortedTransaction(
        sql: @autoclosure () -> String? = nil,
        arguments: @autoclosure () -> StatementArguments? = nil)
    throws
    {
        if isInsideTransactionBlock && sqlite3_get_autocommit(sqliteConnection) != 0 {
            throw DatabaseError(
                resultCode: .SQLITE_ABORT,
                message: "Transaction was aborted",
                sql: sql(),
                arguments: arguments(),
                publicStatementArguments: configuration.publicStatementArguments)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func inTransaction(_ kind: TransactionKind? = nil, _ operations: () throws -> TransactionCompletion) throws {
        
        try beginTransaction(kind)
        
        
        let wasInsideTransactionBlock = isInsideTransactionBlock
        isInsideTransactionBlock = true
        defer {
            isInsideTransactionBlock = wasInsideTransactionBlock
        }
        
        
        
        
        var firstError: Error?
        let needsRollback: Bool
        do {
            let completion = try operations()
            switch completion {
            case .commit:
                
                
                try checkForAbortedTransaction()
                
                
                
                
                isInsideTransactionBlock = wasInsideTransactionBlock
                
                try commit()
                needsRollback = false
            case .rollback:
                needsRollback = true
            }
        } catch {
            firstError = error
            needsRollback = true
        }
        
        if needsRollback {
            do {
                try rollback()
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }
        
        if let firstError {
            throw firstError
        }
    }
    
    
    
    
    
    func isolated<T>(readOnly: Bool = false, _ block: () throws -> T) throws -> T {
        if sqlite3_get_autocommit(sqliteConnection) == 0 {
            
            if readOnly {
                return try self.readOnly(block)
            } else {
                return try block()
            }
        } else {
            var result: T?
            if readOnly {
                
                
                
                try self.readOnly {
                    try inSavepoint {
                        result = try block()
                        return .commit
                    }
                }
            } else {
                try inSavepoint {
                    result = try block()
                    return .commit
                }
            }
            return result!
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func inSavepoint(_ operations: () throws -> TransactionCompletion) throws {
        if !isInsideTransaction {
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            try inTransaction { try operations() }
            return
        }
        
        
        
        
        
        
        
        try execute(sql: "SAVEPOINT grdb")
        
        
        let wasInsideTransactionBlock = isInsideTransactionBlock
        isInsideTransactionBlock = true
        defer {
            isInsideTransactionBlock = wasInsideTransactionBlock
        }
        
        
        
        
        var firstError: Error?
        let needsRollback: Bool
        do {
            let completion = try operations()
            switch completion {
            case .commit:
                
                
                try checkForAbortedTransaction()
                
                
                
                
                isInsideTransactionBlock = wasInsideTransactionBlock
                
                try execute(sql: "RELEASE SAVEPOINT grdb")
                assert(sqlite3_get_autocommit(sqliteConnection) == 0)
                needsRollback = false
            case .rollback:
                needsRollback = true
            }
        } catch {
            firstError = error
            needsRollback = true
        }
        
        if needsRollback {
            do {
                
                
                
                try execute(sql: "ROLLBACK TRANSACTION TO SAVEPOINT grdb")
                try execute(sql: "RELEASE SAVEPOINT grdb")
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }
        
        if let firstError {
            throw firstError
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    public func beginTransaction(_ kind: TransactionKind? = nil) throws {
        
        
        
        
        
        
        
        
        
        let kind = kind ?? (isReadOnly ? .deferred : .immediate)
        try execute(sql: "BEGIN \(kind.rawValue) TRANSACTION")
        assert(sqlite3_get_autocommit(sqliteConnection) == 0)
    }
    
    
    
    
    
    
    public func rollback() throws {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        if isInsideTransaction {
            
            
            
            
            
            
            
            try ignoringInterruption {
                try execute(sql: "ROLLBACK TRANSACTION")
            }
        }
        assert(!isInsideTransaction)
    }
    
    
    
    
    
    
    public func commit() throws {
        try execute(sql: "COMMIT TRANSACTION")
        assert(sqlite3_get_autocommit(sqliteConnection) != 0)
    }
    
    
    
    
    
    
    func resetAllPreparedStatements() {
        var stmt: SQLiteStatement? = sqlite3_next_stmt(sqliteConnection, nil)
        while stmt != nil {
            sqlite3_reset(stmt)
            stmt = sqlite3_next_stmt(sqliteConnection, stmt)
        }
    }
    
    
    
    
    public func releaseMemory() {
        SchedulingWatchdog.preconditionValidQueue(self)
        if let sqliteConnection {
            sqlite3_db_release_memory(sqliteConnection)
        }
        schemaCache.clear()
        internalStatementCache.clear()
        publicStatementCache.clear()
    }
    
    
    
    func erase() throws {
        #if SQLITE_HAS_CODEC
        try dropAllDatabaseObjects()
        #else
        try DatabaseQueue().backup(to: self)
        #endif
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func backup(
        to destDb: Database,
        pagesPerStep: CInt = -1,
        progress: ((DatabaseBackupProgress) throws -> Void)? = nil)
    throws
    {
        try backupInternal(
            to: destDb,
            pagesPerStep: pagesPerStep,
            afterBackupStep: progress)
    }
    
    func backupInternal(
        to destDb: Database,
        pagesPerStep: CInt = -1,
        afterBackupInit: (() -> Void)? = nil,
        afterBackupStep: ((DatabaseBackupProgress) throws -> Void)? = nil)
    throws
    {
        guard let backup = sqlite3_backup_init(destDb.sqliteConnection, "main", sqliteConnection, "main") else {
            throw DatabaseError(resultCode: destDb.lastErrorCode, message: destDb.lastErrorMessage)
        }
        guard Int(bitPattern: backup) != Int(SQLITE_ERROR) else {
            throw DatabaseError()
        }
        
        afterBackupInit?()
        
        do {
            backupLoop: while true {
                let rc = sqlite3_backup_step(backup, pagesPerStep)
                let totalPageCount = Int(sqlite3_backup_pagecount(backup))
                let remainingPageCount = Int(sqlite3_backup_remaining(backup))
                let progress = DatabaseBackupProgress(
                    remainingPageCount: remainingPageCount,
                    totalPageCount: totalPageCount,
                    isCompleted: rc == SQLITE_DONE)
                switch rc {
                case SQLITE_DONE:
                    try? afterBackupStep?(progress)
                    break backupLoop
                case SQLITE_OK:
                    try afterBackupStep?(progress)
                case let code:
                    throw DatabaseError(resultCode: code, message: destDb.lastErrorMessage)
                }
            }
        } catch {
            sqlite3_backup_finish(backup)
            throw error
        }
        
        switch sqlite3_backup_finish(backup) {
        case SQLITE_OK:
            break
        case let code:
            throw DatabaseError(resultCode: code, message: destDb.lastErrorMessage)
        }
        
        
        destDb.clearSchemaCache()
    }
}



@available(*, unavailable)
extension Database: Sendable { }

extension Database {
    
    func countChanges<T>(_ count: inout Int, forTable tableName: String, updates: () throws -> T) throws -> T {
        
        
        
        
        
        
        
        
        
        
        
        
        if try viewExists(tableName) {
            let prevCount = totalChangesCount
            let result = try updates()
            count = totalChangesCount - prevCount
            return result
        } else {
            let result = try updates()
            count = changesCount
            return result
        }
    }
}

extension Database {
    
    
    
    
    public typealias BusyCallback = @Sendable (_ numberOfTries: Int) -> Bool
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public enum BusyMode: Sendable {
        
        
        case immediateError
        
        
        
        case timeout(TimeInterval)
        
        
        
        
        case callback(BusyCallback)
    }
    
    
    
    
    public enum CheckpointMode: CInt, Sendable {
        
        case passive = 0
        
        
        case full = 1
        
        
        case restart = 2
        
        
        case truncate = 3
    }
    
    
    
    
    
    
    public struct CollationName: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        
        
        public init(rawValue: String) {
            self.rawValue = rawValue
        }
        
        
        public static let binary = CollationName(rawValue: "BINARY")
        
        
        public static let nocase = CollationName(rawValue: "NOCASE")
        
        
        public static let rtrim = CollationName(rawValue: "RTRIM")
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public struct ColumnType: RawRepresentable, Hashable, Sendable {
        
        public let rawValue: String
        
        
        public init(rawValue: String) {
            self.rawValue = rawValue
        }
        
        
        public static let text = ColumnType(rawValue: "TEXT")
        
        
        
        
        
        
        
        public static let jsonText = ColumnType(rawValue: "TEXT")
        
        
        public static let jsonb = ColumnType(rawValue: "BLOB")
        
        
        public static let integer = ColumnType(rawValue: "INTEGER")
        
        
        public static let double = ColumnType(rawValue: "DOUBLE")
        
        
        public static let real = ColumnType(rawValue: "REAL")

        
        public static let numeric = ColumnType(rawValue: "NUMERIC")
        
        
        public static let boolean = ColumnType(rawValue: "BOOLEAN")
        
        
        public static let blob = ColumnType(rawValue: "BLOB")
        
        
        public static let date = ColumnType(rawValue: "DATE")
        
        
        public static let datetime = ColumnType(rawValue: "DATETIME")
        
        
        public static let any = ColumnType(rawValue: "ANY")
    }
    
    
    
    
    public enum ConflictResolution: String, Sendable {
        
        case rollback = "ROLLBACK"
        
        
        case abort = "ABORT"
        
        
        case fail = "FAIL"
        
        
        case ignore = "IGNORE"
        
        
        case replace = "REPLACE"
    }
    
    
    
    
    public enum ForeignKeyAction: String, Sendable {
        
        case cascade = "CASCADE"
        
        
        case restrict = "RESTRICT"
        
        
        case setNull = "SET NULL"
        
        
        case setDefault = "SET DEFAULT"
    }
    
    
    public typealias LogErrorFunction = @Sendable (_ resultCode: ResultCode, _ message: String) -> Void
    
    
    
    
    
    public struct StorageClass: RawRepresentable, Hashable, Sendable {
        
        public let rawValue: String
        
        
        public init(rawValue: String) {
            self.rawValue = rawValue
        }
        
        
        public static let integer = StorageClass(rawValue: "INTEGER")
        
        
        public static let real = StorageClass(rawValue: "REAL")
        
        
        public static let text = StorageClass(rawValue: "TEXT")
        
        
        public static let blob = StorageClass(rawValue: "BLOB")
    }
    
    
    
    
    
    
    
    public struct TracingOptions: OptionSet, Sendable {
        
        public let rawValue: CInt
        
        
        public init(rawValue: CInt) {
            self.rawValue = rawValue
        }
        
        
        
        
        public static let statement = TracingOptions(rawValue: SQLITE_TRACE_STMT)
        
        
        
        
        
        public static let profile = TracingOptions(rawValue: SQLITE_TRACE_PROFILE)
    }
    
    
    
    
    
    public enum TraceEvent: CustomStringConvertible {
        
        
        public struct Statement: CustomStringConvertible {
            var sqliteStatement: SQLiteStatement
            var unexpandedSQL: UnsafePointer<CChar>?
            var sqlite3_expanded_sql: @convention(c) (OpaquePointer?) -> UnsafeMutablePointer<CChar>?
            var publicStatementArguments: Bool 
            
            
            
            
            
            
            
            
            public var sql: String {
                if let unexpandedSQL {
                    let sql = String(cString: unexpandedSQL)
                    return sql.hasPrefix("--") ? sql : sql.trimmedSQLStatement
                } else {
                    return String(cString: sqlite3_sql(sqliteStatement)).trimmedSQLStatement
                }
            }
            
            
            
            
            
            
            
            
            
            
            
            
            public var expandedSQL: String {
                if let unexpandedSQL {
                    let sql = String(cString: unexpandedSQL)
                    if sql.hasPrefix("--") { return sql }
                }
                guard let cString = sqlite3_expanded_sql(sqliteStatement) else {
                    return ""
                }
                defer { sqlite3_free(cString) }
                return String(cString: cString).trimmedSQLStatement
            }
            
            public var description: String {
                if publicStatementArguments {
                    return expandedSQL
                } else {
                    return sql
                }
            }
        }
        
        
        
        case statement(Statement)
        
        
        
        case profile(statement: Statement, duration: TimeInterval)
        
        
        
        
        
        
        
        
        
        
        public var description: String {
            switch self {
            case let .statement(statement):
                return statement.description
            case let .profile(statement: statement, duration: duration):
                let durationString = String(format: "%.3f", duration)
                return "\(durationString)s \(statement)"
            }
        }
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        public var expandedDescription: String {
            switch self {
            case let .statement(statement):
                return statement.expandedSQL
            case let .profile(statement: statement, duration: duration):
                let durationString = String(format: "%.3f", duration)
                return "\(durationString)s \(statement.expandedSQL)"
            }
        }
    }
    
    
    
    
    @frozen
    public enum TransactionCompletion: Sendable {
        case commit
        case rollback
    }
    
    
    
    
    public enum TransactionKind: String, Sendable {
        
        case deferred = "DEFERRED"
        
        
        case immediate = "IMMEDIATE"
        
        
        case exclusive = "EXCLUSIVE"
    }
    
    
    
    
    
    
    enum ThreadingMode {
        case `default`
        case multiThread
        case serialized
        
        var SQLiteOpenFlags: CInt {
            switch self {
            case .`default`:
                return 0
            case .multiThread:
                return SQLITE_OPEN_NOMUTEX
            case .serialized:
                return SQLITE_OPEN_FULLMUTEX
            }
        }
    }
}



@available(*, unavailable)
extension Database.TraceEvent: Sendable { }



@available(*, unavailable)
extension Database.TraceEvent.Statement: Sendable { }
