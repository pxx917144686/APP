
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

import XCTest
@testable import GRDB

class DatabasePoolReleaseMemoryTests: GRDBTestCase {
    
    func testDatabasePoolDeinitClosesAllConnections() throws {
        let openConnectionCountMutex = Mutex(0)
        let totalOpenConnectionCountMutex = Mutex(0)
        
        dbConfiguration.onConnectionDidOpen {
            totalOpenConnectionCountMutex.increment()
            openConnectionCountMutex.increment()
        }
        
        dbConfiguration.onConnectionDidClose {
            openConnectionCountMutex.decrement()
        }
        
        
        
        do {
            
            let dbPool = try makeDatabasePool()
            
            try dbPool.write { db in
                try db.execute(sql: "CREATE TABLE items (id INTEGER PRIMARY KEY)")
            }
            
            try dbPool.read { _ in }
        }
        
        
        XCTAssertEqual(totalOpenConnectionCountMutex.load(), 2)
        
        
        XCTAssertEqual(openConnectionCountMutex.load(), 0)
    }
    
#if os(iOS)
    func testDatabasePoolReleasesMemoryOnPressureEvent() throws {
        
        let expectation = self.expectation(description: "Reader connection closed")
        
        var configuration = Configuration()
        configuration.onConnectionWillClose { conn in
            if sqlite3_db_readonly(conn, nil) != 0 {
                expectation.fulfill()
            }
        }
        let dbPool = try makeDatabasePool(configuration: configuration)
        
        
        try dbPool.read { _ in }
        
        
        NotificationCenter.default.post(
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil)
        
        
        withExtendedLifetime(dbPool) { _ in
            waitForExpectations(timeout: 0.5)
        }
    }
    
    func testDatabasePoolDoesNotReleaseMemoryOnPressureEventIfDisabled() throws {
        
        let expectation = self.expectation(description: "Reader connection closed")
        expectation.isInverted = true
        
        var configuration = Configuration()
        configuration.automaticMemoryManagement = false
        configuration.onConnectionWillClose { conn in
            if sqlite3_db_readonly(conn, nil) != 0 {
                expectation.fulfill()
            }
        }
        let dbPool = try makeDatabasePool(configuration: configuration)
        
        
        try dbPool.read { _ in }
        
        
        NotificationCenter.default.post(
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil)
        
        
        withExtendedLifetime(dbPool) { _ in
            waitForExpectations(timeout: 0.5)
        }
    }
    
    
    func testDatabasePoolDoesNotPreventConcurrentReadsOnPressureEvent() throws {
        let dbPool = try makeDatabasePool()
        
        
        let semaphore = DispatchSemaphore(value: 0)
        dbPool.asyncRead { _ in
            semaphore.wait()
        }
        
        
        NotificationCenter.default.post(
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil)
        
        
        try dbPool.read { _ in }
        
        
        semaphore.signal()
    }
    
#endif
    
    func test_DatabasePool_releaseMemory_closes_reader_connections() throws {
        
        let openConnectionCountMutex = Mutex(0)
        let totalOpenConnectionCountMutex = Mutex(0)
        
        dbConfiguration.onConnectionDidOpen {
            totalOpenConnectionCountMutex.increment()
            openConnectionCountMutex.increment()
        }
        
        dbConfiguration.onConnectionDidClose {
            openConnectionCountMutex.decrement()
        }
        
        let dbPool = try makeDatabasePool()
        try dbPool.write { db in
            try db.execute(sql: "CREATE TABLE items (id INTEGER PRIMARY KEY)")
            for _ in 0..<2 {
                try db.execute(sql: "INSERT INTO items (id) VALUES (NULL)")
            }
        }
        
        
        
        
        
        let s1 = DispatchSemaphore(value: 0)
        
        
        
        let s2 = DispatchSemaphore(value: 0)
        
        
        let s3 = DispatchSemaphore(value: 0)
        
        
        let block1 = { () in
            try! dbPool.read { db in
                let cursor = try Row.fetchCursor(db, sql: "SELECT * FROM items")
                XCTAssertTrue(try cursor.next() != nil)
                s1.signal()
                _ = s2.wait(timeout: .distantFuture)
                XCTAssertTrue(try cursor.next() != nil)
                s3.signal()
                XCTAssertTrue(try cursor.next() == nil)
            }
        }
        let block2 = { () in
            _ = s1.wait(timeout: .distantFuture)
            try! dbPool.read { db in
                let cursor = try Row.fetchCursor(db, sql: "SELECT * FROM items")
                XCTAssertTrue(try cursor.next() != nil)
                s2.signal()
                XCTAssertTrue(try cursor.next() != nil)
                XCTAssertTrue(try cursor.next() == nil)
            }
        }
        let block3 = { () in
            _ = s3.wait(timeout: .distantFuture)
            dbPool.releaseMemory()
        }
        let blocks = [block1, block2, block3]
        DispatchQueue.concurrentPerform(iterations: blocks.count) { index in 
            blocks[index]()
        }
        
        
        XCTAssertEqual(totalOpenConnectionCountMutex.load(), 3)
        
        
        XCTAssertEqual(openConnectionCountMutex.load(), 1)
    }
    
    func test_DatabasePool_releaseMemory_closes_reader_connections_when_persistentReadOnlyConnections_is_false() throws {
        let persistentConnectionCountMutex = Mutex(0)
        
        dbConfiguration.onConnectionDidOpen {
            persistentConnectionCountMutex.increment()
        }
        
        dbConfiguration.onConnectionDidClose {
            persistentConnectionCountMutex.decrement()
        }
        
        dbConfiguration.persistentReadOnlyConnections = false
        
        let dbPool = try makeDatabasePool()
        XCTAssertEqual(persistentConnectionCountMutex.load(), 1) 
        
        try dbPool.read { _ in }
        XCTAssertEqual(persistentConnectionCountMutex.load(), 2) 
        
        dbPool.releaseMemory()
        XCTAssertEqual(persistentConnectionCountMutex.load(), 1) 
    }
    
    func test_DatabasePool_releaseMemory_does_not_close_reader_connections_when_persistentReadOnlyConnections_is_true() throws {
        let persistentConnectionCountMutex = Mutex(0)
        
        dbConfiguration.onConnectionDidOpen {
            persistentConnectionCountMutex.increment()
        }
        
        dbConfiguration.onConnectionDidClose {
            persistentConnectionCountMutex.decrement()
        }
        
        dbConfiguration.persistentReadOnlyConnections = true
        
        let dbPool = try makeDatabasePool()
        XCTAssertEqual(persistentConnectionCountMutex.load(), 1) 
        
        try dbPool.read { _ in }
        XCTAssertEqual(persistentConnectionCountMutex.load(), 2) 
        
        dbPool.releaseMemory()
        XCTAssertEqual(persistentConnectionCountMutex.load(), 2) 
    }
    
    func testBlocksRetainConnection() throws {
        let openConnectionCountMutex = Mutex(0)
        let totalOpenConnectionCountMutex = Mutex(0)
        
        dbConfiguration.onConnectionDidOpen {
            totalOpenConnectionCountMutex.increment()
            openConnectionCountMutex.increment()
        }
        
        dbConfiguration.onConnectionDidClose {
            openConnectionCountMutex.decrement()
        }
        
        
        
        
        let s1 = DispatchSemaphore(value: 0)
        
        
        let s2 = DispatchSemaphore(value: 0)
        
        
        
        let (block1, block2) = { () -> (() -> (), () -> ()) in
            var dbPool: DatabasePool? = try! self.makeDatabasePool()
            try! dbPool!.write { db in
                try db.execute(sql: "CREATE TABLE items (id INTEGER PRIMARY KEY)")
            }
            
            let block1 = { () in
                _ = s1.wait(timeout: .distantFuture)
                dbPool = nil
                s2.signal()
            }
            let block2 = { [weak dbPool] () in
                if let dbPool {
                    try! dbPool.read { db in
                        s1.signal()
                        _ = s2.wait(timeout: .distantFuture)
                        XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM items"), 0)
                    }
                } else {
                    XCTFail("expect non nil dbPool")
                }
            }
            return (block1, block2)
        }()
        let blocks = [block1, block2]
        DispatchQueue.concurrentPerform(iterations: blocks.count) { index in
            blocks[index]()
        }
        
        
        XCTAssertEqual(totalOpenConnectionCountMutex.load(), 2)
        
        
        XCTAssertEqual(openConnectionCountMutex.load(), 0)
    }
    
    func testStatementDoNotRetainDatabaseConnection() throws {
        
        
        
        let s1 = DispatchSemaphore(value: 0)
        
        
        let s2 = DispatchSemaphore(value: 0)
        
        
        let (block1, block2) = { () -> (() -> (), () -> ()) in
            var dbPool: DatabasePool? = try! self.makeDatabasePool()
            let block1 = { () in
                _ = s1.wait(timeout: .distantFuture)
                dbPool = nil
                s2.signal()
            }
            let block2 = { [weak dbPool] () in
                var statement: Statement? = nil
                do {
                    if let dbPool {
                        do {
                            try dbPool.write { db in
                                statement = try db.makeStatement(sql: "CREATE TABLE items (id INTEGER PRIMARY KEY)")
                                s1.signal()
                            }
                        } catch {
                            XCTFail("error: \(error)")
                        }
                    } else {
                        XCTFail("expect non nil dbPool")
                    }
                }
                _ = s2.wait(timeout: .distantFuture)
                XCTAssertTrue(statement != nil)
                XCTAssertTrue(dbPool == nil)
            }
            return (block1, block2)
        }()
        let blocks = [block1, block2]
        DispatchQueue.concurrentPerform(iterations: blocks.count) { index in
            blocks[index]()
        }
    }
}
