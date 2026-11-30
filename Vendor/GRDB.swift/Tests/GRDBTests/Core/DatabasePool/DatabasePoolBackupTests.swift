import GRDB

class DatabasePoolBackupTests: BackupTestCase {
    
    func testDatabaseWriterBackup() throws {
        
        let source = try makeDatabasePool(filename: "source.sqlite", configuration: Configuration())
        let destination = try makeDatabasePool(filename: "destination.sqlite", configuration: Configuration())
        try testDatabaseWriterBackup(from: source, to: destination)
    }
    
    func testDatabaseBackup() throws {
        let source = try makeDatabasePool(filename: "source.sqlite", configuration: Configuration())
        let destination = try makeDatabasePool(filename: "destination.sqlite", configuration: Configuration())
        try testDatabaseBackup(from: source, to: destination)
    }
    
    













































}
