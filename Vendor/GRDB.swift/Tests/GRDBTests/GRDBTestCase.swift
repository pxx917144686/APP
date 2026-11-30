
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

import Foundation
import XCTest
@testable import GRDB


struct SQLiteDiagnostic {
    var resultCode: ResultCode
    var message: String
}
private let lastSQLiteDiagnosticMutex = Mutex<SQLiteDiagnostic?>(nil)
var lastSQLiteDiagnostic: SQLiteDiagnostic? { lastSQLiteDiagnosticMutex.load() }
let logErrorSetup: Void = {
    Database.logError = { (resultCode, message) in
        lastSQLiteDiagnosticMutex.store(SQLiteDiagnostic(resultCode: resultCode, message: message))
    }
}()

class GRDBTestCase: XCTestCase {
    
    var dbConfiguration: Configuration!
    
    
    func makeDatabaseQueue(filename: String? = nil) throws -> DatabaseQueue {
        try makeDatabaseQueue(filename: filename, configuration: dbConfiguration)
    }
    
    
    func makeDatabaseQueue(filename: String? = nil, configuration: Configuration) throws -> DatabaseQueue {
        try FileManager.default.createDirectory(atPath: dbDirectoryPath, withIntermediateDirectories: true, attributes: nil)
        let dbPath = (dbDirectoryPath as NSString).appendingPathComponent(filename ?? ProcessInfo.processInfo.globallyUniqueString)
        let dbQueue = try DatabaseQueue(path: dbPath, configuration: configuration)
        try setup(dbQueue)
        return dbQueue
    }
    
    
    func makeDatabasePool(filename: String? = nil) throws -> DatabasePool {
        try makeDatabasePool(filename: filename, configuration: dbConfiguration)
    }
    
    
    func makeDatabasePool(filename: String? = nil, configuration: Configuration) throws -> DatabasePool {
        try FileManager.default.createDirectory(atPath: dbDirectoryPath, withIntermediateDirectories: true, attributes: nil)
        let dbPath = (dbDirectoryPath as NSString).appendingPathComponent(filename ?? ProcessInfo.processInfo.globallyUniqueString)
        let dbPool = try DatabasePool(path: dbPath, configuration: configuration)
        try setup(dbPool)
        return dbPool
    }
    
    
    
    func setup(_ dbWriter: some DatabaseWriter) throws {
    }
    
    
    private var dbDirectoryPath: String!
    
    let _sqlQueriesMutex: Mutex<[String]> = Mutex([])
    
    
    var sqlQueries: [String] { _sqlQueriesMutex.load() }
    
    
    var lastSQLQuery: String? {
        
        sqlQueries.last { !$0.hasPrefix("--") }
    }
    
    override func setUp() {
        super.setUp()
        
        _ = logErrorSetup
        
        let dbPoolDirectoryName = "GRDBTestCase-\(ProcessInfo.processInfo.globallyUniqueString)"
        dbDirectoryPath = (NSTemporaryDirectory() as NSString).appendingPathComponent(dbPoolDirectoryName)
        do { try FileManager.default.removeItem(atPath: dbDirectoryPath) } catch { }
        
        dbConfiguration = Configuration()
        
        
        dbConfiguration.onConnectionWillClose { sqliteConnection in
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            var stmt: SQLiteStatement? = sqlite3_next_stmt(sqliteConnection, nil)
            while stmt != nil {
                XCTAssertTrue(sqlite3_stmt_readonly(stmt) != 0 || sqlite3_stmt_busy(stmt) == 0)
                stmt = sqlite3_next_stmt(sqliteConnection, stmt)
            }
        }
        
        dbConfiguration.prepareDatabase { [_sqlQueriesMutex] db in
            db.trace { event in
                _sqlQueriesMutex.withLock {
                    $0.append(event.expandedDescription)
                }
            }
            
            #if GRDBCIPHER_USE_ENCRYPTION
            try db.usePassphrase("secret")
            #endif
        }
        
        clearSQLQueries()
    }
    
    override func tearDown() {
        super.tearDown()
        do { try FileManager.default.removeItem(atPath: dbDirectoryPath) } catch { }
    }
    
    func clearSQLQueries() {
        _sqlQueriesMutex.store([])
    }
    
    func assertNoError(file: StaticString = #file, line: UInt = #line, _ test: () throws -> Void) {
        do {
            try test()
        } catch {
            XCTFail("unexpected error: \(error)", file: file, line: line)
        }
    }
    
    func assertDidExecute(sql: String, file: StaticString = #file, line: UInt = #line) {
        XCTAssertTrue(sqlQueries.contains(sql), "Did not execute \(sql)", file: file, line: line)
    }
    
    func assert(_ record: some EncodableRecord, isEncodedIn row: Row, file: StaticString = #file, line: UInt = #line) throws {
        let recordDict = try record.databaseDictionary
        let rowDict = Dictionary(row, uniquingKeysWith: { (left, _) in left })
        XCTAssertEqual(recordDict, rowDict, file: file, line: line)
    }
    
    
    func assertEqualSQL(_ lhs: String, _ rhs: String, file: StaticString = #file, line: UInt = #line) {
        
        let cs = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ";"))
        XCTAssertEqual(lhs.trimmingCharacters(in: cs), rhs.trimmingCharacters(in: cs), file: file, line: line)
    }
    
    
    func assertEqualSQL(
        _ db: Database,
        _ request: some FetchRequest,
        _ sql: String,
        file: StaticString = #file,
        line: UInt = #line)
    throws
    {
        try request.makeStatement(db).makeCursor().next()
        assertEqualSQL(lastSQLQuery!, sql, file: file, line: line)
    }
    
    
    func assertEqualSQL(
        _ db: Database,
        _ expression: some SQLExpressible,
        _ sql: String,
        file: StaticString = #file,
        line: UInt = #line)
    throws
    {
        let request: SQLRequest<Row> = "SELECT \(expression)"
        try assertEqualSQL(db, request, "SELECT \(sql)", file: file, line: line)
    }
    
    
    func assertEqualSQL(
        _ databaseReader: some DatabaseReader,
        _ request: some FetchRequest,
        _ sql: String,
        file: StaticString = #file,
        line: UInt = #line)
    throws
    {
        try databaseReader.unsafeRead { db in
            try assertEqualSQL(db, request, sql, file: file, line: line)
        }
    }

    func sql(
        _ databaseReader: some DatabaseReader,
        _ request: some FetchRequest)
    -> String
    {
        try! databaseReader.unsafeRead { db in
            try request.makeStatement(db).makeCursor().next()
            return lastSQLQuery!
        }
    }
}

#if SWIFT_PACKAGE
let testBundle = Bundle.module
#else
let testBundle = Bundle(for: GRDBTestCase.self)
#endif

extension FetchRequest {
    
    func makeStatement(_ db: Database) throws -> Statement {
        try makePreparedRequest(db, forSingleResult: false).statement
    }
    
    
    func build(_ db: Database) throws -> (sql: String, arguments: StatementArguments) {
        let statement = try makePreparedRequest(db, forSingleResult: false).statement
        return (sql: statement.sql, arguments: statement.arguments)
    }
}


struct AnyValueReducer<Fetched, Value>: ValueReducer {
    private var __fetch: @Sendable (Database) throws -> Fetched
    private var __value: (Fetched) -> Value?
    
    init(
        fetch: @escaping @Sendable (Database) throws -> Fetched,
        value: @escaping (Fetched) -> Value?)
    {
        self.__fetch = fetch
        self.__value = value
    }
    
    func _makeFetcher() -> AnyValueReducerFetcher<Fetched> {
        AnyValueReducerFetcher(fetch: __fetch)
    }
    
    func _value(_ fetched: Fetched) -> Value? {
        __value(fetched)
    }
}


struct AnyValueReducerFetcher<Fetched>: _ValueReducerFetcher {
    private var _fetch: @Sendable (Database) throws -> Fetched
    
    init(fetch: @escaping @Sendable (Database) throws -> Fetched) {
        self._fetch = fetch
    }
    
    func fetch(_ db: Database) throws -> Fetched {
        try _fetch(db)
    }
}
