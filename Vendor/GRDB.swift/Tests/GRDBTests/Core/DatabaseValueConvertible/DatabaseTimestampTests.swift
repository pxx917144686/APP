import XCTest
import GRDB

struct DatabaseTimestamp: DatabaseValueConvertible {
    
    
    
    
    
    
    
    
    let date: Date
    
    
    
    init?(_ date: Date?) {
        guard let date else {
            return nil
        }
        self.date = date
    }
    
    
    
    
    
    var databaseValue: DatabaseValue {
        date.timeIntervalSince1970.databaseValue
    }
    
    
    static func fromDatabaseValue(_ dbValue: DatabaseValue) -> DatabaseTimestamp? {
        
        
        guard let timeInterval = Double.fromDatabaseValue(dbValue) else {
            
            return nil
        }
        return DatabaseTimestamp(Date(timeIntervalSince1970: timeInterval))
    }
}


class DatabaseTimestampTests: GRDBTestCase {

    func testDatabaseTimestamp() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.inDatabase { db in
            try db.execute(sql: "CREATE TABLE dates (date DATETIME)")
            let storedDate = Date()
            try db.execute(sql: "INSERT INTO dates (date) VALUES (?)", arguments: [DatabaseTimestamp(storedDate)])
            let fetchedDate = try DatabaseTimestamp.fetchOne(db, sql: "SELECT date FROM dates")!.date
            let delta = storedDate.timeIntervalSince(fetchedDate)
            XCTAssertTrue(abs(delta) < 0.1)
        }
    }
}
