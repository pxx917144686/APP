import XCTest
@testable import GRDB

class DatabasePoolSchemaCacheTests : GRDBTestCase {
    
    func testCache() throws {
        let dbPool = try makeDatabasePool()
        
        try dbPool.write { db in
            try db.execute(sql: "CREATE TABLE items (id INTEGER PRIMARY KEY, email TEXT UNIQUE, foo INT, bar DOUBLE)")
            try db.execute(sql: "CREATE INDEX foobar ON items(foo, bar)")
        }
        
        try dbPool.write { db in
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") == nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") == nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") == nil)
        }
        
        try dbPool.read { db in
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") == nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") == nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") == nil)
        }
        
        try dbPool.read { db in
            
            _ = try db.primaryKey("items")
            _ = try db.columns(in: "items")
            _ = try db.indexes(on: "items")
            
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") != nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") != nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") != nil)
        }
        
        try dbPool.read { db in
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") != nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") != nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") != nil)
        }
        
        try dbPool.write { db in
            
            _ = try db.primaryKey("items")
            _ = try db.columns(in: "items")
            _ = try db.indexes(on: "items")
            
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") != nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") != nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") != nil)
        }
        
        try dbPool.write { db in
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") != nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") != nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") != nil)
        }
        
        try dbPool.write { db in
            
            try db.execute(sql: "DROP TABLE items")
            
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") == nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") == nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") == nil)
        }
        
        try dbPool.read { db in
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") == nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") == nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") == nil)
        }
        
        try dbPool.read { db in
            do {
                
                
                _ = try db.primaryKey("items")
                XCTFail()
            } catch let error as DatabaseError {
                XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
                XCTAssertEqual(error.message!, "no such table: items")
                XCTAssertEqual(error.description, "SQLite error 1: no such table: items")
            }
        }
    }
    
    





































    
    func testCacheSnapshotIsolation() throws {
        
        
        let dbPool = try makeDatabasePool()
        
        
        
        
        
        let s1 = DispatchSemaphore(value: 0)
        
        
        let s2 = DispatchSemaphore(value: 0)
        
        
        
        let s3 = DispatchSemaphore(value: 0)
        
        
        let s4 = DispatchSemaphore(value: 0)
        

        let block1 = { () in
            try! dbPool.writeWithoutTransaction { db in
                try db.execute(sql: "CREATE TABLE foo(id INTEGER PRIMARY KEY)")
                
                _ = try db.primaryKey("foo")
                
                XCTAssertNotNil(db.schemaCache[.main].primaryKey("foo"))
                s1.signal()
                _ = s2.wait(timeout: .distantFuture)
                try db.execute(sql: "DROP TABLE foo")
                
                XCTAssertNil(db.schemaCache[.main].primaryKey("foo"))
                s3.signal()
                _ = s4.wait(timeout: .distantFuture)
                
                XCTAssertNil(db.schemaCache[.main].primaryKey("foo"))
            }
        }
        let block2 = { () in
            _ = s1.wait(timeout: .distantFuture)
            try! dbPool.read { db in
                
                try db.makeStatement(sql: "SELECT * FROM sqlite_master").makeCursor().next()
                
                _ = try db.primaryKey("foo")
                
                XCTAssertNotNil(db.schemaCache[.main].primaryKey("foo"))
                s2.signal()
                _ = s3.wait(timeout: .distantFuture)
                
                XCTAssertNotNil(db.schemaCache[.main].primaryKey("foo"))
                
                _ = try db.primaryKey("foo")
                s4.signal()
            }
        }
        let blocks = [block1, block2]
        DispatchQueue.concurrentPerform(iterations: blocks.count) { index in
            blocks[index]()
        }
    }
    
    func testUnsafeReaderHasDatabaseCache() throws {
        let dbPool = try makeDatabasePool()
        
        try dbPool.write { db in
            try db.execute(sql: "CREATE TABLE items (id INTEGER PRIMARY KEY, email TEXT UNIQUE, foo INT, bar DOUBLE)")
            try db.execute(sql: "CREATE INDEX foobar ON items(foo, bar)")
        }
        
        try dbPool.unsafeRead { db in
            
            XCTAssertTrue(db.schemaCache[.main].primaryKey("items") == nil)
            XCTAssertTrue(db.schemaCache[.main].columns(in: "items") == nil)
            XCTAssertTrue(db.schemaCache[.main].indexes(on: "items") == nil)
            
            
            _ = try db.primaryKey("items")
            _ = try db.columns(in: "items")
            _ = try db.indexes(on: "items")
            
            
            XCTAssertFalse(db.schemaCache[.main].primaryKey("items") == nil)
            XCTAssertFalse(db.schemaCache[.main].columns(in: "items") == nil)
            XCTAssertFalse(db.schemaCache[.main].indexes(on: "items") == nil)
        }
    }
}
