import XCTest
import GRDB

private struct AppConfiguration: Codable {
    
    private var id = 1
    
    
    private var storedText: String?
    
    
    
    var text: String {
        get { storedText ?? "default" }
        set { storedText = newValue }
    }
    
    mutating func resetText() {
        storedText = nil
    }
}

extension AppConfiguration {
    
    static let `default` = AppConfiguration()
}


extension AppConfiguration: FetchableRecord, PersistableRecord {
    
    func willUpdate(_ db: Database, columns: Set<String>) throws {
        
        if try !exists(db) {
            try AppConfiguration.default.insert(db)
        }
    }
    
    
    
    static func find(_ db: Database) throws -> AppConfiguration {
        try fetchOne(db) ?? .default
    }
}

class SingletonUserDefaultsTest: GRDBTestCase {
    private func createEmptyAppConfigurationTable(_ db: Database) throws {
        
        try db.create(table: "appConfiguration") { t in
            
            t.primaryKey("id", .integer, onConflict: .replace).check { $0 == 1 }
            
            
            t.column("storedText", .text)
            
        }
    }
    
    func test_find_in_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            let config = try AppConfiguration.find(db)
            
            XCTAssertEqual(config.text, "default")
        }
    }
    
    func test_find_in_populated_database_null() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try AppConfiguration().insert(db)
            
            let config = try AppConfiguration.find(db)
            
            XCTAssertEqual(config.text, "default")
        }
    }
    
    func test_find_from_populated_database_not_null() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try db.execute(sql: "INSERT INTO appConfiguration(storedText) VALUES ('initial')")
            
            let config = try AppConfiguration.find(db)
            
            XCTAssertEqual(config.text, "initial")
        }
    }
    
    func test_save_in_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            var appConfiguration = try AppConfiguration.find(db)
            appConfiguration.text = "test"
            try appConfiguration.save(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "storedText": "test"])
        }
    }
    
    func test_save_in_populated_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try db.execute(sql: "INSERT INTO appConfiguration(storedText) VALUES ('initial')")
            
            var appConfiguration = try AppConfiguration.find(db)
            appConfiguration.text = "test"
            try appConfiguration.save(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "storedText": "test"])
        }
    }
    
    func test_reset_and_save_in_populated_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try db.execute(sql: "INSERT INTO appConfiguration(storedText) VALUES ('initial')")
            
            var appConfiguration = try AppConfiguration.find(db)
            appConfiguration.resetText()
            try appConfiguration.save(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "default")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "storedText": nil])
        }
    }
    
    func test_update_changes_in_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            var config = try AppConfiguration.find(db)
            try config.updateChanges(db) {
                $0.text = "test"
            }
            
            XCTAssertEqual(config.text, "test")
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "storedText": "test"])
        }
    }
    
    func test_update_changes_in_populated_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try db.execute(sql: "INSERT INTO appConfiguration(storedText) VALUES ('initial')")
            
            var config = try AppConfiguration.find(db)
            try config.updateChanges(db) {
                $0.text = "test"
            }
            
            XCTAssertEqual(config.text, "test")
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "storedText": "test"])
        }
    }
}
