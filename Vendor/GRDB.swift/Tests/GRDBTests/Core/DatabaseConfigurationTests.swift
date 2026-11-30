import XCTest
import GRDB

class DatabaseConfigurationTests: GRDBTestCase {
    
    
    func testPrepareDatabase() throws {
        
        let connectionCountMutex = Mutex(0)
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            connectionCountMutex.increment()
        }
        
        connectionCountMutex.store(0)
        _ = try DatabaseQueue(configuration: configuration)
        XCTAssertEqual(connectionCountMutex.load(), 1)
        
        connectionCountMutex.store(0)
        _ = try makeDatabaseQueue(configuration: configuration)
        XCTAssertEqual(connectionCountMutex.load(), 1)
        
        connectionCountMutex.store(0)
        let pool = try makeDatabasePool(configuration: configuration)
        XCTAssertEqual(connectionCountMutex.load(), 1) 
        
        connectionCountMutex.store(0)
        try pool.read { _ in }
        XCTAssertEqual(connectionCountMutex.load(), 1) 
        
        connectionCountMutex.store(0)
        try pool.makeSnapshot().read { _ in }
        XCTAssertEqual(connectionCountMutex.load(), 1) 
        
#if SQLITE_ENABLE_SNAPSHOT && !SQLITE_DISABLE_SNAPSHOT
        connectionCountMutex.store(0)
        let snapshotPool = try pool.makeSnapshotPool()
        XCTAssertEqual(connectionCountMutex.load(), 1) 
        try snapshotPool.read { _ in }
        XCTAssertEqual(connectionCountMutex.load(), 2) 
#endif
    }
    
    func testPrepareDatabaseError() throws {
        struct TestError: Error { }
        let errorMutex: Mutex<TestError?> = Mutex(nil)
        
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            if let error = errorMutex.load() {
                throw error
            }
        }
        
        
        
        do {
            errorMutex.store(TestError())
            _ = try makeDatabaseQueue(configuration: configuration)
            XCTFail("Expected TestError")
        } catch is TestError { }
        
        do {
            errorMutex.store(TestError())
            _ = try makeDatabasePool(configuration: configuration)
            XCTFail("Expected TestError")
        } catch is TestError { }
        
        do {
            errorMutex.store(nil)
            let pool = try makeDatabasePool(configuration: configuration)
            
            do {
                errorMutex.store(TestError())
                try pool.read { _ in }
                XCTFail("Expected TestError")
            } catch is TestError { }
            
            do {
                errorMutex.store(TestError())
                _ = try pool.makeSnapshot()
                XCTFail("Expected TestError")
            } catch is TestError { }
            
#if SQLITE_ENABLE_SNAPSHOT && !SQLITE_DISABLE_SNAPSHOT
            do {
                errorMutex.store(TestError())
                _ = try pool.makeSnapshotPool()
                XCTFail("Expected TestError")
            } catch is TestError { }
#endif
        }
    }
    
    
    
    func testAcceptsDoubleQuotedStringLiteralsDefault() throws {
        let configuration = Configuration()
        XCTAssertFalse(configuration.acceptsDoubleQuotedStringLiterals)
    }
    
    func testAcceptsDoubleQuotedStringLiteralsTrue() throws {
        var configuration = Configuration()
        configuration.acceptsDoubleQuotedStringLiterals = true
        let dbQueue = try makeDatabaseQueue(configuration: configuration)
        try dbQueue.inDatabase { db in
            try db.execute(sql: """
                CREATE TABLE player(name TEXT);
                INSERT INTO player DEFAULT VALUES;
                """)
        }
        
        
        let foo = try dbQueue.inDatabase { db in
            try String.fetchOne(db, sql: "SELECT \"foo\" FROM player")
        }
        XCTAssertEqual(foo, "foo")
        
        
        try dbQueue.inDatabase { db in
            try db.execute(sql: "CREATE INDEX i ON player(\"foo\")")
        }
    }
    
    func testAcceptsDoubleQuotedStringLiteralsFalse() throws {
        var configuration = Configuration()
        configuration.acceptsDoubleQuotedStringLiterals = false
        let dbQueue = try makeDatabaseQueue(configuration: configuration)
        try dbQueue.inDatabase { db in
            try db.execute(sql: """
                CREATE TABLE player(name TEXT);
                INSERT INTO player DEFAULT VALUES;
                """)
        }
        
        
        do {
            let foo = try dbQueue.inDatabase { db in
                try String.fetchOne(db, sql: "SELECT \"foo\" FROM player")
            }
            if Database.sqliteLibVersionNumber >= 3029000 {
                XCTFail("Expected error")
            } else {
                XCTAssertEqual(foo, "foo")
            }
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
            XCTAssertEqual(error.sql, "SELECT \"foo\" FROM player")
        }
        
        
        do {
            try dbQueue.inDatabase { db in
                try db.execute(sql: "CREATE INDEX i ON player(\"foo\")")
            }
            if Database.sqliteLibVersionNumber >= 3029000 {
                XCTFail("Expected error")
            }
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
            XCTAssertEqual(error.sql, "CREATE INDEX i ON player(\"foo\")")
        }
    }
    
    
    
    func testBusyModeImmediate() throws {
        let dbQueue1 = try makeDatabaseQueue(filename: "test.sqlite")
        #if GRDBCIPHER_USE_ENCRYPTION
        
        
        
        try dbQueue1.inDatabase { db in
            try db.execute(sql: "CREATE TABLE SQLCipherWorkAround (foo INTEGER)")
        }
        #endif
        
        var configuration2 = dbQueue1.configuration
        configuration2.busyMode = .immediateError
        let dbQueue2 = try makeDatabaseQueue(filename: "test.sqlite", configuration: configuration2)
        
        let s1 = DispatchSemaphore(value: 0)
        let s2 = DispatchSemaphore(value: 0)
        let queue = DispatchQueue.global(qos: .default)
        let group = DispatchGroup()
        
        queue.async(group: group) {
            do {
                try dbQueue1.inTransaction(.exclusive) { db in
                    s2.signal()
                    queue.asyncAfter(deadline: .now() + 1) {
                        s1.signal()
                    }
                    _ = s1.wait(timeout: .distantFuture)
                    return .commit
                }
            } catch {
                XCTFail("\(error)")
            }
        }
        
        queue.async(group: group) {
            do {
                _ = s2.wait(timeout: .distantFuture)
                try dbQueue2.inTransaction(.exclusive) { db in return .commit }
                XCTFail("Expected error")
            } catch DatabaseError.SQLITE_BUSY {
            } catch {
                XCTFail("\(error)")
            }
        }
        
        _ = group.wait(timeout: .distantFuture)
    }
    
    func testBusyModeTimeoutTooShort() throws {
        let dbQueue1 = try makeDatabaseQueue(filename: "test.sqlite")
        #if GRDBCIPHER_USE_ENCRYPTION
        
        
        
        try dbQueue1.inDatabase { db in
            try db.execute(sql: "CREATE TABLE SQLCipherWorkAround (foo INTEGER)")
        }
        #endif

        var configuration2 = dbQueue1.configuration
        configuration2.busyMode = .timeout(0.1)
        let dbQueue2 = try makeDatabaseQueue(filename: "test.sqlite", configuration: configuration2)

        let s1 = DispatchSemaphore(value: 0)
        let s2 = DispatchSemaphore(value: 0)
        let queue = DispatchQueue.global(qos: .default)
        let group = DispatchGroup()

        queue.async(group: group) {
            do {
                try dbQueue1.inTransaction(.exclusive) { db in
                    
                    s2.signal()
                    
                    _ = s1.wait(timeout: .distantFuture)
                    return .commit
                }
            } catch {
                XCTFail("\(error)")
            }
        }

        queue.async(group: group) {
            do {
                
                _ = s2.wait(timeout: .distantFuture)
                try dbQueue2.inTransaction(.exclusive) { db in return .commit }
                XCTFail("Expected error")
            } catch DatabaseError.SQLITE_BUSY {
            } catch {
                XCTFail("\(error)")
            }
            
            s1.signal()
        }

        _ = group.wait(timeout: .distantFuture)
    }
    
    func testBusyModeTimeoutTooLong() throws {
        let dbQueue1 = try makeDatabaseQueue(filename: "test.sqlite")
        #if GRDBCIPHER_USE_ENCRYPTION
        
        
        
        try dbQueue1.inDatabase { db in
            try db.execute(sql: "CREATE TABLE SQLCipherWorkAround (foo INTEGER)")
        }
        #endif
        
        var configuration2 = dbQueue1.configuration
        configuration2.busyMode = .timeout(1)
        let dbQueue2 = try makeDatabaseQueue(filename: "test.sqlite", configuration: configuration2)
        
        let s1 = DispatchSemaphore(value: 0)
        let s2 = DispatchSemaphore(value: 0)
        let queue = DispatchQueue.global(qos: .default)
        let group = DispatchGroup()
        
        queue.async(group: group) {
            do {
                try dbQueue1.inTransaction(.exclusive) { db in
                    
                    s2.signal()
                    
                    queue.asyncAfter(deadline: .now() + 0.1) {
                        s1.signal()
                    }
                    _ = s1.wait(timeout: .distantFuture)
                    return .commit
                }
            } catch {
                XCTFail("\(error)")
            }
        }
        
        queue.async(group: group) {
            do {
                
                _ = s2.wait(timeout: .distantFuture)
                try dbQueue2.inTransaction(.exclusive) { db in return .commit }
            } catch {
                XCTFail("\(error)")
            }
        }
        
        _ = group.wait(timeout: .distantFuture)
    }
}
