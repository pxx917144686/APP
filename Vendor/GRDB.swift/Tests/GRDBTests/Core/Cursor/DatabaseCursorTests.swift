import XCTest
import GRDB

class DatabaseCursorTests: GRDBTestCase {
    
    
    func testNextReturnsNilAfterExhaustion() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.inDatabase { db in
            do {
                let cursor = try Int.fetchCursor(db, sql: "SELECT 1 WHERE 0")
                XCTAssert(try cursor.next() == nil) 
                XCTAssert(try cursor.next() == nil) 
            }
            do {
                let cursor = try Int.fetchCursor(db, sql: "SELECT 1")
                XCTAssertEqual(try cursor.next()!,  1)
                XCTAssert(try cursor.next() == nil) 
                XCTAssert(try cursor.next() == nil) 
            }
            do {
                let cursor = try Int.fetchCursor(db, sql: "SELECT 1 UNION ALL SELECT 2")
                XCTAssertEqual(try cursor.next()!, 1)
                XCTAssertEqual(try cursor.next()!, 2)
                XCTAssert(try cursor.next() == nil) 
                XCTAssert(try cursor.next() == nil) 
            }
        }
    }

    
    func testNextFollowedByForEach() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.inDatabase { db in
            do {
                let cursor = try Int.fetchCursor(db, sql: "SELECT 1")
                XCTAssertEqual(try cursor.next()!,  1)
                try cursor.forEach { _ in
                    XCTFail("Cursor iteration should have ended")
                }
                XCTAssert(try cursor.next() == nil) 
            }
            do {
                let cursor = try Int.fetchCursor(db, sql: "SELECT 1 UNION SELECT 2")
                XCTAssertEqual(try cursor.next()!,  1)
                try cursor.forEach { i in
                    XCTAssertEqual(i,  2)
                }
                XCTAssert(try cursor.next() == nil) 
            }
            do {
                let cursor = try Int.fetchCursor(db, sql: "SELECT 1 UNION SELECT 2 UNION SELECT 3")
                XCTAssertEqual(try cursor.next()!,  1)
                try XCTAssertEqual(Array(cursor), [2, 3])
                XCTAssert(try cursor.next() == nil) 
            }
            do {
                struct Break: Error { }
                let cursor = try Int.fetchCursor(db, sql: "SELECT 1 UNION SELECT 2 UNION SELECT 3")
                try? cursor.forEach { i in
                    XCTAssertEqual(i,  1)
                    throw Break()
                }
                try? cursor.forEach { i in
                    XCTAssertEqual(i,  2)
                    throw Break()
                }
                try? cursor.forEach { i in
                    XCTAssertEqual(i,  3)
                    throw Break()
                }
                XCTAssert(try cursor.next() == nil) 
            }
        }
    }
    
    
    func testStepError() throws {
        let dbQueue = try makeDatabaseQueue()
        let customError = NSError(domain: "Custom", code: 0xDEAD)
        try dbQueue.inDatabase { db in
            db.add(function: DatabaseFunction("throw", argumentCount: 0, pure: true) { _ in throw customError })
            let cursor = try Int.fetchCursor(db, sql: "SELECT throw()")
            do {
                _ = try cursor.next()
                XCTFail()
            } catch let error as DatabaseError {
                XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
                XCTAssertEqual(error.message, "\(customError)")
                XCTAssertEqual(error.sql!, "SELECT throw()")
                XCTAssertEqual(error.description, "SQLite error 1: \(customError) - while executing `SELECT throw()`")
            }
        }
    }

    
    func testStepDatabaseError() throws {
        let dbQueue = try makeDatabaseQueue()
        let customError = DatabaseError(resultCode: ResultCode(rawValue: 0xDEAD), message: "custom error")
        try dbQueue.inDatabase { db in
            db.add(function: DatabaseFunction("throw", argumentCount: 0, pure: true) { _ in throw customError })
            let cursor = try Int.fetchCursor(db, sql: "SELECT throw()")
            do {
                _ = try cursor.next()
                XCTFail()
            } catch let error as DatabaseError {
                XCTAssertEqual(error.resultCode.rawValue, 0xAD)
                XCTAssertEqual(error.extendedResultCode.rawValue, 0xDEAD)
                XCTAssertEqual(error.message, "custom error")
                XCTAssertEqual(error.sql!, "SELECT throw()")
                XCTAssertEqual(error.description, "SQLite error 173: custom error - while executing `SELECT throw()`")
            }
        }
    }
    
    
    func testIssue583() throws {
        struct User: Codable, TableRecord, FetchableRecord, MutablePersistableRecord {
            static let databaseTableName: String = "user"
            
            var id: Int64?
            var username: String
            var isFlagged: Bool
            
            init(id: Int64? = nil, username: String, isFlagged: Bool = false) {
                self.id = id
                self.username = username
                self.isFlagged = isFlagged
            }
            
            mutating func didInsert(_ inserted: InsertionSuccess) {
                id = inserted.rowID
            }
        }
        
        struct FlagUser: Codable, TableRecord, FetchableRecord, MutablePersistableRecord {
            static let databaseTableName: String = "flagUser"
            
            var username: String
        }
        
        let queue = try makeDatabaseQueue()
        try queue.write { database in
            try database.create(table: User.databaseTableName) { definition in
                definition.column("id", .integer).primaryKey(autoincrement: true)
                definition.column("username", .text).notNull()
                definition.column("isFlagged", .boolean).notNull().defaults(to: false)
            }
            
            try database.create(table: FlagUser.databaseTableName) { definition in
                definition.column("username", .text).notNull()
            }
            
            try [Int](0...50).forEach {
                var user = User(username: "User\($0)")
                try user.insert(database)
            }
            
            try [Int](40...60).forEach {
                var flag = FlagUser(username: "User\($0)")
                try flag.insert(database)
            }
        }
        
        let query = "SELECT * FROM flagUser WHERE (SELECT COUNT(id) FROM user WHERE username = flagUser.username AND isFlagged = 1) = 0"
        try queue.inDatabase { database in
            let cursor = try FlagUser.fetchCursor(database, sql: query)
            while let flagged = try cursor.next() {
                _ = try User.fetchOne(database, sql: "SELECT * FROM user WHERE username = '\(flagged.username)' LIMIT 1") ??
                    User(username: flagged.username)
            }
        }
        
        
        
        
        


































    }
    
    
    func testAssociatedType() throws {
        func accept(_ cursor: some DatabaseCursor<String>) { }
        func useCursor(_ db: Database) throws {
            let cursor = try String.fetchCursor(db, sql: "SELECT 'foo'")
            accept(cursor)
        }
    }
    
    
    let profilingSQL = """
        WITH RECURSIVE
          cnt(x) AS (VALUES(1) UNION ALL SELECT x+1 FROM cnt WHERE x<10000000)
        SELECT x FROM cnt
        """
    
    
    func testRowCursorStep() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: RowCursor = try Row.fetchCursor(db, sql: profilingSQL)
            while let _ = try cursor.next() { }
        }
    }
    
    
    func testRowCursorForEach() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: RowCursor = try Row.fetchCursor(db, sql: profilingSQL)
            try cursor.forEach { _ in }
        }
    }
    
    
    func testDatabaseValueCursorStep() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: DatabaseValueCursor<Int> = try Int.fetchCursor(db, sql: profilingSQL)
            while let _ = try cursor.next() { }
        }
    }
    
    
    func testDatabaseValueCursorForEach() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: DatabaseValueCursor<Int> = try Int.fetchCursor(db, sql: profilingSQL)
            try cursor.forEach { _ in }
        }
    }
    
    
    func testNullableDatabaseValueCursorStep() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: DatabaseValueCursor<Int?> = try Optional<Int>.fetchCursor(db, sql: profilingSQL)
            while let _ = try cursor.next() { }
        }
    }
    
    
    func testNullableDatabaseValueCursorForEach() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: DatabaseValueCursor<Int?> = try Optional<Int>.fetchCursor(db, sql: profilingSQL)
            try cursor.forEach { _ in }
        }
    }
    
    
    func testFastDatabaseValueCursorStep() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: FastDatabaseValueCursor<Int> = try Int.fetchCursor(db, sql: profilingSQL)
            while let _ = try cursor.next() { }
        }
    }
    
    
    func testFastDatabaseValueCursorForEach() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: FastDatabaseValueCursor<Int> = try Int.fetchCursor(db, sql: profilingSQL)
            try cursor.forEach { _ in }
        }
    }
    
    
    func testFastNullableDatabaseValueCursorStep() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: FastDatabaseValueCursor<Int?> = try Optional<Int>.fetchCursor(db, sql: profilingSQL)
            while let _ = try cursor.next() { }
        }
    }
    
    
    func testFastNullableDatabaseValueCursorForEach() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: FastDatabaseValueCursor<Int?> = try Optional<Int>.fetchCursor(db, sql: profilingSQL)
            try cursor.forEach { _ in }
        }
    }
    
    
    func testRecordCursorStep() throws {
        struct S: FetchableRecord { init(row: Row) { } }
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: RecordCursor<S> = try S.fetchCursor(db, sql: profilingSQL)
            while let _ = try cursor.next() { }
        }
    }
    
    
    func testRecordCursorForEach() throws {
        struct S: FetchableRecord { init(row: Row) { } }
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.read { db in
            let cursor: RecordCursor<S> = try S.fetchCursor(db, sql: profilingSQL)
            try cursor.forEach { _ in }
        }
    }
}
