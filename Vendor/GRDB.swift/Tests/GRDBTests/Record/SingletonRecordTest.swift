import XCTest
import GRDB

private struct AppConfiguration: Codable {
    
    private var id = 1
    
    
    var text: String
    
    
    init(text: String) {
        self.text = text
    }
}

extension AppConfiguration {
    
    static let `default` = AppConfiguration(text: "default")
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

class SingletonRecordTest: GRDBTestCase {
    private func createEmptyAppConfigurationTable(_ db: Database) throws {
        
        try db.create(table: "appConfiguration") { t in
            
            t.primaryKey("id", .integer, onConflict: .replace).check { $0 == 1 }
            
            
            t.column("text", .text).notNull()
            
        }
    }
    
    func test_fetch_from_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            let config = try AppConfiguration.find(db)
            
            XCTAssertEqual(config.text, "default")
        }
    }
    
    func test_fetch_from_populated_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try AppConfiguration(text: "initial").insert(db)
            
            let config = try AppConfiguration.find(db)
            
            XCTAssertEqual(config.text, "initial")
        }
    }
    
    func test_insert_in_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            try AppConfiguration(text: "test").insert(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_insert_in_populated_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try AppConfiguration(text: "initial").insert(db)
            
            try AppConfiguration(text: "test").insert(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_update_in_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            try AppConfiguration(text: "test").update(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_update_in_populated_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try AppConfiguration(text: "initial").insert(db)
            
            try AppConfiguration(text: "test").update(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_update_changes_in_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            var config = try AppConfiguration.find(db)
            try config.updateChanges(db) {
                $0.text = "test"
            }
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_update_changes_in_populated_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try AppConfiguration(text: "initial").insert(db)
            
            var config = try AppConfiguration.find(db)
            try config.updateChanges(db) {
                $0.text = "test"
            }
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_save_in_empty_database() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            try AppConfiguration(text: "test").save(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_save_in_populated() throws {
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try AppConfiguration(text: "initial").insert(db)
            
            try AppConfiguration(text: "test").save(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_upsert_in_empty_database() throws {
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
        guard Database.sqliteLibVersionNumber >= 3035000 else {
            throw XCTSkip("UPSERT is not available")
        }
#else
        guard #available(iOS 15, macOS 12, tvOS 15, watchOS 8, *) else {
            throw XCTSkip("UPSERT is not available")
        }
#endif
        
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            
            try AppConfiguration(text: "test").upsert(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
    
    func test_upsert_in_populated_database() throws {
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
        guard Database.sqliteLibVersionNumber >= 3035000 else {
            throw XCTSkip("UPSERT is not available")
        }
#else
        guard #available(iOS 15, macOS 12, tvOS 15, watchOS 8, *) else {
            throw XCTSkip("UPSERT is not available")
        }
#endif
        
        try makeDatabaseQueue().write { db in
            
            try createEmptyAppConfigurationTable(db)
            try AppConfiguration(text: "initial").insert(db)
            
            try AppConfiguration(text: "test").upsert(db)
            
            try XCTAssertEqual(AppConfiguration.find(db).text, "test")
            let row = try XCTUnwrap(Row.fetchOne(db, sql: "SELECT * FROM appConfiguration"))
            XCTAssertEqual(row, ["id": 1, "text": "test"])
        }
    }
}
