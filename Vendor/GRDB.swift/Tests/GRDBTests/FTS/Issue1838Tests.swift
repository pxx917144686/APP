import GRDB
import XCTest

class Issue1838Tests: GRDBTestCase {
    
    
    
    
    
    func test_interrupted_rollback() throws {
        let dbQueue = try makeDatabaseQueue()
        
        try dbQueue.inDatabase { db in
            try db.execute(sql: "CREATE VIRTUAL TABLE documents USING FTS5(content)")
            try db.inTransaction {
                try db.execute(sql: "INSERT INTO documents(content) VALUES ('Document')")
                dbQueue.interrupt()
                return .rollback
            }
        }
        
        let documentCount = try dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM documents")!
        }
        XCTAssertEqual(documentCount, 0)
    }
    
    
    func test_interrupted_commit() throws {
        let dbQueue = try makeDatabaseQueue()
        
        try dbQueue.write { db in
            try db.execute(sql: "CREATE VIRTUAL TABLE documents USING FTS5(content)")
        }
        
        do {
            try dbQueue.write { db in
                try db.execute(sql: "INSERT INTO documents(content) VALUES ('Document')")
                dbQueue.interrupt()
            }
            
            
        } catch DatabaseError.SQLITE_INTERRUPT {
            
        }
        
        
        try dbQueue.read { db in
            try db.execute(sql: "SELECT COUNT(*) FROM documents")
        }
    }
}
