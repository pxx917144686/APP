import XCTest
import GRDB




class EmptyRecordWithoutInitializer : Record {
    
}









class RecordWithMutablePropertyAndRowInitializer : Record {
    var name: String?
    
    required init(row: Row) throws {
        try super.init(row: row)    
        self.name = "toto"          
    }
}


class RecordWithMutablePropertyAndEmptyInitializer : Record {
    var name: String?
    
    override init() {
        super.init()                
        self.name = "toto"          
    }
    
    required init(row: Row) throws { 
        try super.init(row: row)     
    }
}


class RecordWithMutablePropertyAndCustomInitializer : Record {
    var name: String?
    
    init(name: String? = nil) {
        self.name = name
        super.init()                
    }

    required init(row: Row) throws { 
        try super.init(row: row)     
    }
}


class RecordWithImmutableProperty : Record {
    let initializedFromRow: Bool
    
    required init(row: Row) throws { 
        initializedFromRow = true    
        try super.init(row: row)     
    }
}


class RecordWithPedigree : Record {
    let initializedFromRow: Bool
    
    override init() {
        initializedFromRow = false  
        super.init()                
    }
    
    required init(row: Row) throws { 
        initializedFromRow = true    
        try super.init(row: row)     
    }
}


class RecordWithImmutablePropertyAndCustomInitializer : Record {
    let initializedFromRow: Bool
    
    init(name: String? = nil) {
        initializedFromRow = false  
        super.init()                
    }
    
    required init(row: Row) throws { 
        initializedFromRow = true    
        try super.init(row: row)     
    }
}

class RecordInitializersTests : GRDBTestCase {
    
    func testFetchedRecordAreInitializedFromRow() throws {
        
        
        
        
        XCTAssertFalse(RecordWithPedigree().initializedFromRow)
        
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.inDatabase { db in
            try db.execute(sql: "CREATE TABLE pedigrees (foo INTEGER)")
            try db.execute(sql: "INSERT INTO pedigrees (foo) VALUES (NULL)")
            
            let pedigree = try RecordWithPedigree.fetchOne(db, sql: "SELECT * FROM pedigrees")!
            XCTAssertTrue(pedigree.initializedFromRow)  
        }
    }
}
