import XCTest
import GRDB

class DatabaseMigratorTests : GRDBTestCase {
    
    
    func testMigrateAnyDatabaseWriter(writer: any DatabaseWriter) throws {
        let migrator = DatabaseMigrator()
        try migrator.migrate(writer)
    }
    
    func testEmptyMigratorSync() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            let migrator = DatabaseMigrator()
            try migrator.migrate(writer)
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testEmptyMigratorAsync() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            let expectation = self.expectation(description: "")
            let migrator = DatabaseMigrator()
            migrator.asyncMigrate(writer, completion: { dbResult in
                
                let db = try! dbResult.get()
                
                
                try! db.execute(sql: "CREATE TABLE t(a)")
                expectation.fulfill()
            })
            waitForExpectations(timeout: 5, handler: nil)
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testEmptyMigratorPublisher() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            let migrator = DatabaseMigrator()
            let publisher = migrator.migratePublisher(writer)
            let recorder = publisher.record()
            try wait(for: recorder.single, timeout: 1)
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testNonEmptyMigratorSync() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("createPersons") { db in
                try db.execute(sql: """
                    CREATE TABLE persons (
                        id INTEGER PRIMARY KEY,
                        name TEXT)
                    """)
            }
            migrator.registerMigration("createPets") { db in
                try db.execute(sql: """
                    CREATE TABLE pets (
                        id INTEGER PRIMARY KEY,
                        masterID INTEGER NOT NULL
                                 REFERENCES persons(id)
                                 ON DELETE CASCADE ON UPDATE CASCADE,
                        name TEXT)
                    """)
            }
            
            var migrator2 = migrator
            migrator2.registerMigration("destroyPersons") { db in
                try db.execute(sql: "DROP TABLE pets")
            }
            
            try migrator.migrate(writer)
            try writer.read { db in
                XCTAssertTrue(try db.tableExists("persons"))
                XCTAssertTrue(try db.tableExists("pets"))
            }
            
            try migrator2.migrate(writer)
            try writer.read { db in
                XCTAssertTrue(try db.tableExists("persons"))
                XCTAssertFalse(try db.tableExists("pets"))
            }
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testNonEmptyMigratorAsync() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("createPersons") { db in
                try db.execute(sql: """
                    CREATE TABLE persons (
                        id INTEGER PRIMARY KEY,
                        name TEXT)
                    """)
            }
            migrator.registerMigration("createPets") { db in
                try db.execute(sql: """
                    CREATE TABLE pets (
                        id INTEGER PRIMARY KEY,
                        masterID INTEGER NOT NULL
                                 REFERENCES persons(id)
                                 ON DELETE CASCADE ON UPDATE CASCADE,
                        name TEXT)
                    """)
            }
            
            var migrator2 = migrator
            migrator2.registerMigration("destroyPersons") { db in
                try db.execute(sql: "DROP TABLE pets")
            }
            
            let expectation = self.expectation(description: "")
            migrator.asyncMigrate(writer, completion: { [migrator2] dbResult in
                
                let db = try! dbResult.get()
                
                XCTAssertTrue(try! db.tableExists("persons"))
                XCTAssertTrue(try! db.tableExists("pets"))
                
                migrator2.asyncMigrate(writer, completion: { dbResult in
                    
                    let db = try! dbResult.get()
                    
                    XCTAssertTrue(try! db.tableExists("persons"))
                    XCTAssertFalse(try! db.tableExists("pets"))
                    expectation.fulfill()
                })
            })
            waitForExpectations(timeout: 5, handler: nil)
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testNonEmptyMigratorPublisher() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("createPersons") { db in
                try db.execute(sql: """
                    CREATE TABLE persons (
                        id INTEGER PRIMARY KEY,
                        name TEXT)
                    """)
            }
            migrator.registerMigration("createPets") { db in
                try db.execute(sql: """
                    CREATE TABLE pets (
                        id INTEGER PRIMARY KEY,
                        masterID INTEGER NOT NULL
                                 REFERENCES persons(id)
                                 ON DELETE CASCADE ON UPDATE CASCADE,
                        name TEXT)
                    """)
            }
            
            var migrator2 = migrator
            migrator2.registerMigration("destroyPersons") { db in
                try db.execute(sql: "DROP TABLE pets")
            }
            
            do {
                let publisher = migrator.migratePublisher(writer)
                let recorder = publisher.record()
                try wait(for: recorder.single, timeout: 1)
                try writer.read { db in
                    XCTAssertTrue(try db.tableExists("persons"))
                    XCTAssertTrue(try db.tableExists("pets"))
                }
            }
            
            do {
                let publisher = migrator2.migratePublisher(writer)
                let recorder = publisher.record()
                try wait(for: recorder.single, timeout: 1)
                try writer.read { db in
                    XCTAssertTrue(try db.tableExists("persons"))
                    XCTAssertFalse(try db.tableExists("pets"))
                }
            }
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }

    func testEmptyMigratorPublisherIsAsynchronous() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            let migrator = DatabaseMigrator()
            let expectation = self.expectation(description: "")
            let semaphore = DispatchSemaphore(value: 0)
            let cancellable = migrator.migratePublisher(writer).sink(
                receiveCompletion: { _ in },
                receiveValue: { _ in
                    semaphore.wait()
                    expectation.fulfill()
                })
            
            semaphore.signal()
            waitForExpectations(timeout: 5, handler: nil)
            cancellable.cancel()
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testNonEmptyMigratorPublisherIsAsynchronous() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("first", migrate: { _ in })
            let expectation = self.expectation(description: "")
            let semaphore = DispatchSemaphore(value: 0)
            let cancellable = migrator.migratePublisher(writer).sink(
                receiveCompletion: { _ in },
                receiveValue: { _ in
                    semaphore.wait()
                    expectation.fulfill()
                })
            
            semaphore.signal()
            waitForExpectations(timeout: 5, handler: nil)
            cancellable.cancel()
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testMigratorPublisherDefaultScheduler() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test<Writer: DatabaseWriter>(writer: Writer) {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("first", migrate: { _ in })
            let expectation = self.expectation(description: "")
            expectation.expectedFulfillmentCount = 2 
            let cancellable = migrator.migratePublisher(writer).sink(
                receiveCompletion: { completion in
                    dispatchPrecondition(condition: .onQueue(.main))
                    expectation.fulfill()
                },
                receiveValue: { _ in
                    dispatchPrecondition(condition: .onQueue(.main))
                    expectation.fulfill()
                })
            
            waitForExpectations(timeout: 5, handler: nil)
            cancellable.cancel()
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testMigratorPublisherCustomScheduler() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test<Writer: DatabaseWriter>(writer: Writer) {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("first", migrate: { _ in })
            let queue = DispatchQueue(label: "test")
            let expectation = self.expectation(description: "")
            expectation.expectedFulfillmentCount = 2 
            let cancellable = migrator.migratePublisher(writer, receiveOn: queue).sink(
                receiveCompletion: { completion in
                    dispatchPrecondition(condition: .onQueue(queue))
                    expectation.fulfill()
                },
                receiveValue: { _ in
                    dispatchPrecondition(condition: .onQueue(queue))
                    expectation.fulfill()
                })
            
            waitForExpectations(timeout: 5, handler: nil)
            cancellable.cancel()
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }

    func testMigrateUpTo() throws {
#if !canImport(Combine)
        throw XCTSkip("Combine not supported on this platform")
#else
        func test(writer: some DatabaseWriter) throws {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("a") { db in
                try db.execute(sql: "CREATE TABLE a (id INTEGER PRIMARY KEY)")
            }
            migrator.registerMigration("b") { db in
                try db.execute(sql: "CREATE TABLE b (id INTEGER PRIMARY KEY)")
            }
            migrator.registerMigration("c") { db in
                try db.execute(sql: "CREATE TABLE c (id INTEGER PRIMARY KEY)")
            }
            
            
            try migrator.migrate(writer, upTo: "a")
            try writer.read { db in
                XCTAssertTrue(try db.tableExists("a"))
                XCTAssertFalse(try db.tableExists("b"))
            }
            
            
            try migrator.migrate(writer, upTo: "a")
            try writer.read { db in
                XCTAssertTrue(try db.tableExists("a"))
                XCTAssertFalse(try db.tableExists("b"))
            }
            
            
            try migrator.migrate(writer, upTo: "c")
            try writer.read { db in
                XCTAssertTrue(try db.tableExists("a"))
                XCTAssertTrue(try db.tableExists("b"))
                XCTAssertTrue(try db.tableExists("c"))
            }
            
            
            try migrator.migrate(writer, upTo: "c")
            try migrator.migrate(writer)
            
            
            
            
            
            
        }
        
        try Test(test).run { try DatabaseQueue() }
        try Test(test).runAtTemporaryDatabasePath { try DatabaseQueue(path: $0) }
        try Test(test).runAtTemporaryDatabasePath { try DatabasePool(path: $0) }
#endif
    }
    
    func testMigrationFailureTriggersRollback() throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("createPersons") { db in
            try db.execute(sql: "CREATE TABLE persons (id INTEGER PRIMARY KEY, name TEXT)")
            try db.execute(sql: "CREATE TABLE pets (masterId INTEGER NOT NULL REFERENCES persons(id), name TEXT)")
            try db.execute(sql: "INSERT INTO persons (name) VALUES ('Arthur')")
        }
        migrator.registerMigration("foreignKeyError") { db in
            try db.execute(sql: "INSERT INTO persons (name) VALUES ('Barbara')")
            
            try db.execute(sql: "INSERT INTO pets (masterId, name) VALUES (?, ?)", arguments: [123, "Bobby"])
        }
        
        
        do {
            let dbQueue = try makeDatabaseQueue()
            do {
                try migrator.migrate(dbQueue)
                XCTFail("Expected error")
            } catch let error as DatabaseError {
                
                
                
                XCTAssertEqual(error.extendedResultCode, .SQLITE_CONSTRAINT_FOREIGNKEY)
                XCTAssertEqual(error.resultCode, .SQLITE_CONSTRAINT)
                XCTAssertEqual(error.message, #"FOREIGN KEY constraint violation - from pets(masterId) to persons(id), in [masterId:123 name:"Bobby"]"#)
                
                let names = try dbQueue.inDatabase { db in
                    try String.fetchAll(db, sql: "SELECT name FROM persons")
                }
                XCTAssertEqual(names, ["Arthur"])
            }
        }
        
        
        do {
            let expectation = self.expectation(description: "")
            let dbQueue = try makeDatabaseQueue()
            migrator.asyncMigrate(dbQueue, completion: { dbResult in
                
                
                
                guard case let .failure(error as DatabaseError) = dbResult else {
                    XCTFail("Expected DatabaseError")
                    expectation.fulfill()
                    return
                }
                
                XCTAssertEqual(error.extendedResultCode, .SQLITE_CONSTRAINT_FOREIGNKEY)
                XCTAssertEqual(error.resultCode, .SQLITE_CONSTRAINT)
                XCTAssertEqual(error.message, #"FOREIGN KEY constraint violation - from pets(masterId) to persons(id), in [masterId:123 name:"Bobby"]"#)
                
                dbQueue.asyncRead { dbResult in
                    let names = try! String.fetchAll(dbResult.get(), sql: "SELECT name FROM persons")
                    XCTAssertEqual(names, ["Arthur"])
                    
                    expectation.fulfill()
                }
            })
            waitForExpectations(timeout: 5, handler: nil)
        }
    }
    
    func testForeignKeyViolation() throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("createPersons") { db in
            try db.execute(sql: "CREATE TABLE persons (id INTEGER PRIMARY KEY, name TEXT, tmp TEXT)")
            try db.execute(sql: "CREATE TABLE pets (masterId INTEGER NOT NULL REFERENCES persons(id), name TEXT)")
            try db.execute(sql: "INSERT INTO persons (name) VALUES ('Arthur')")
            let personId = db.lastInsertedRowID
            try db.execute(sql: "INSERT INTO pets (masterId, name) VALUES (?, 'Bobby')", arguments:[personId])
        }
        migrator.registerMigration("removePersonTmpColumn") { db in
            
            try db.execute(sql: "CREATE TABLE new_persons (id INTEGER PRIMARY KEY, name TEXT)")
            try db.execute(sql: "INSERT INTO new_persons SELECT id, name FROM persons")
            try db.execute(sql: "DROP TABLE persons")
            try db.execute(sql: "ALTER TABLE new_persons RENAME TO persons")
        }
        migrator.registerMigration("foreignKeyError") { db in
            try db.execute(sql: "INSERT INTO persons (name) VALUES ('Barbara')")
            
            try db.execute(sql: "INSERT INTO pets (masterId, name) VALUES (?, ?)", arguments: [123, "Bobby"])
        }
        
        let dbQueue = try makeDatabaseQueue()
        do {
            try migrator.migrate(dbQueue)
            XCTFail("Expected error")
        } catch let error as DatabaseError {
            
            
            
            XCTAssertEqual(error.extendedResultCode, .SQLITE_CONSTRAINT_FOREIGNKEY)
            XCTAssertEqual(error.resultCode, .SQLITE_CONSTRAINT)
            XCTAssertEqual(error.message, #"FOREIGN KEY constraint violation - from pets(masterId) to persons(id), in [masterId:123 name:"Bobby"]"#)
            
            try dbQueue.inDatabase { db in
                
                var rows = try Row.fetchAll(db, sql: "SELECT * FROM persons")
                XCTAssertEqual(rows.count, 1)
                var row = rows.first!
                XCTAssertEqual(row["name"] as String, "Arthur")
                
                
                XCTAssertEqual(Array(row.columnNames), ["id", "name"])
                
                
                rows = try Row.fetchAll(db, sql: "SELECT * FROM pets")
                XCTAssertEqual(rows.count, 1)
                row = rows.first!
                XCTAssertEqual(row["name"] as String, "Bobby")
            }
        }
    }
    
    func testAppliedMigrations() throws {
        var migrator = DatabaseMigrator()
        
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertEqual(dbQueue.read(migrator.appliedMigrations), [])
        }
        
        
        
        migrator.registerMigration("1", migrate: { _ in })
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertEqual(dbQueue.read(migrator.appliedMigrations), [])
            try migrator.migrate(dbQueue, upTo: "1")
            try XCTAssertEqual(dbQueue.read(migrator.appliedMigrations), ["1"])
        }
        
        
        
        migrator.registerMigration("2", migrate: { _ in })
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertEqual(dbQueue.read(migrator.appliedMigrations), [])
            try migrator.migrate(dbQueue, upTo: "1")
            try XCTAssertEqual(dbQueue.read(migrator.appliedMigrations), ["1"])
            try migrator.migrate(dbQueue, upTo: "2")
            try XCTAssertEqual(dbQueue.read(migrator.appliedMigrations), ["1", "2"])
        }
    }
    
    func testCompletedMigrations() throws {
        var migrator = DatabaseMigrator()
        
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertEqual(dbQueue.read(migrator.completedMigrations), [])
            try XCTAssertTrue(dbQueue.read(migrator.hasCompletedMigrations))
        }
        
        
        
        migrator.registerMigration("1", migrate: { _ in })
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertEqual(dbQueue.read(migrator.completedMigrations), [])
            try XCTAssertFalse(dbQueue.read(migrator.hasCompletedMigrations))
            try migrator.migrate(dbQueue, upTo: "1")
            try XCTAssertEqual(dbQueue.read(migrator.completedMigrations), ["1"])
            try XCTAssertTrue(dbQueue.read(migrator.hasCompletedMigrations))
        }
        
        
        
        migrator.registerMigration("2", migrate: { _ in })
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertEqual(dbQueue.read(migrator.completedMigrations), [])
            try XCTAssertFalse(dbQueue.read(migrator.hasCompletedMigrations))
            try migrator.migrate(dbQueue, upTo: "1")
            try XCTAssertEqual(dbQueue.read(migrator.completedMigrations), ["1"])
            try XCTAssertFalse(dbQueue.read(migrator.hasCompletedMigrations))
            try migrator.migrate(dbQueue, upTo: "2")
            try XCTAssertEqual(dbQueue.read(migrator.completedMigrations), ["1", "2"])
            try XCTAssertTrue(dbQueue.read(migrator.hasCompletedMigrations))
        }
    }
    
    func testSuperseded() throws {
        var migrator = DatabaseMigrator()
        
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertFalse(dbQueue.read(migrator.hasBeenSuperseded))
        }
        
        
        
        migrator.registerMigration("1", migrate: { _ in })
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertFalse(dbQueue.read(migrator.hasBeenSuperseded))
            try migrator.migrate(dbQueue, upTo: "1")
            try XCTAssertFalse(dbQueue.read(migrator.hasBeenSuperseded))
        }
        
        
        
        migrator.registerMigration("2", migrate: { _ in })
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try XCTAssertFalse(dbQueue.read(migrator.hasBeenSuperseded))
            try migrator.migrate(dbQueue, upTo: "1")
            try XCTAssertFalse(dbQueue.read(migrator.hasBeenSuperseded))
            try migrator.migrate(dbQueue, upTo: "2")
            try XCTAssertFalse(dbQueue.read(migrator.hasBeenSuperseded))
        }
    }
    
    func testMergedMigrators() throws {
        
        var migrator1 = DatabaseMigrator()
        migrator1.registerMigration("1", migrate: { _ in })
        migrator1.registerMigration("3", migrate: { _ in })
        
        let dbQueue = try makeDatabaseQueue()
        try migrator1.migrate(dbQueue)
        
        try XCTAssertEqual(dbQueue.read(migrator1.appliedMigrations), ["1", "3"])
        try XCTAssertEqual(dbQueue.read(migrator1.appliedIdentifiers), ["1", "3"])
        try XCTAssertEqual(dbQueue.read(migrator1.completedMigrations), ["1", "3"])
        try XCTAssertTrue(dbQueue.read(migrator1.hasCompletedMigrations))
        try XCTAssertFalse(dbQueue.read(migrator1.hasBeenSuperseded))
        
        
        
        var migrator2 = DatabaseMigrator()
        migrator2.registerMigration("1", migrate: { _ in })
        migrator2.registerMigration("2", migrate: { _ in })
        migrator2.registerMigration("3", migrate: { _ in })
        
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1", "3"])
        try XCTAssertEqual(dbQueue.read(migrator2.appliedIdentifiers), ["1", "3"])
        try XCTAssertEqual(dbQueue.read(migrator2.completedMigrations), ["1"])
        try XCTAssertFalse(dbQueue.read(migrator2.hasCompletedMigrations))
        try XCTAssertFalse(dbQueue.read(migrator2.hasBeenSuperseded))
        
        
        try migrator2.migrate(dbQueue)
        
        try XCTAssertEqual(dbQueue.read(migrator1.appliedMigrations), ["1", "3"])
        try XCTAssertEqual(dbQueue.read(migrator1.appliedIdentifiers), ["1", "2", "3"])
        try XCTAssertEqual(dbQueue.read(migrator1.completedMigrations), ["1", "3"])
        try XCTAssertTrue(dbQueue.read(migrator1.hasCompletedMigrations))
        try XCTAssertTrue(dbQueue.read(migrator1.hasBeenSuperseded))
        
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1", "2", "3"])
        try XCTAssertEqual(dbQueue.read(migrator2.appliedIdentifiers), ["1", "2", "3"])
        try XCTAssertEqual(dbQueue.read(migrator2.completedMigrations), ["1", "2", "3"])
        try XCTAssertTrue(dbQueue.read(migrator2.hasCompletedMigrations))
        try XCTAssertFalse(dbQueue.read(migrator2.hasBeenSuperseded))
        
        
        
        var migrator3 = migrator2
        migrator3.registerMigration("4", migrate: { _ in })
        
        try XCTAssertEqual(dbQueue.read(migrator3.appliedMigrations), ["1", "2", "3"])
        try XCTAssertEqual(dbQueue.read(migrator3.appliedIdentifiers), ["1", "2", "3"])
        try XCTAssertEqual(dbQueue.read(migrator3.completedMigrations), ["1", "2", "3"])
        try XCTAssertFalse(dbQueue.read(migrator3.hasCompletedMigrations))
        try XCTAssertFalse(dbQueue.read(migrator3.hasBeenSuperseded))
        
        
        try migrator3.migrate(dbQueue)
        
        try XCTAssertEqual(dbQueue.read(migrator1.appliedMigrations), ["1", "3"])
        try XCTAssertEqual(dbQueue.read(migrator1.appliedIdentifiers), ["1", "2", "3", "4"])
        try XCTAssertEqual(dbQueue.read(migrator1.completedMigrations), ["1", "3"])
        try XCTAssertTrue(dbQueue.read(migrator1.hasCompletedMigrations))
        try XCTAssertTrue(dbQueue.read(migrator1.hasBeenSuperseded))
        
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1", "2", "3"])
        try XCTAssertEqual(dbQueue.read(migrator2.appliedIdentifiers), ["1", "2", "3", "4"])
        try XCTAssertEqual(dbQueue.read(migrator2.completedMigrations), ["1", "2", "3"])
        try XCTAssertTrue(dbQueue.read(migrator2.hasCompletedMigrations))
        try XCTAssertTrue(dbQueue.read(migrator2.hasBeenSuperseded))
        
        try XCTAssertEqual(dbQueue.read(migrator3.appliedMigrations), ["1", "2", "3", "4"])
        try XCTAssertEqual(dbQueue.read(migrator3.appliedIdentifiers), ["1", "2", "3", "4"])
        try XCTAssertEqual(dbQueue.read(migrator3.completedMigrations), ["1", "2", "3", "4"])
        try XCTAssertTrue(dbQueue.read(migrator3.hasCompletedMigrations))
        try XCTAssertFalse(dbQueue.read(migrator3.hasBeenSuperseded))
    }
    
    
    func testEraseDatabaseOnSchemaChangeDoesNotDeadLockOnTargetQueue() throws {
        dbConfiguration.targetQueue = DispatchQueue(label: "target")
        let dbQueue = try makeDatabaseQueue()
        
        var migrator = DatabaseMigrator()
        migrator.eraseDatabaseOnSchemaChange = true
        migrator.registerMigration("1", migrate: { _ in })
        try XCTAssertFalse(dbQueue.read(migrator.hasSchemaChanges))
        try migrator.migrate(dbQueue)
        
        migrator.registerMigration("2", migrate: { _ in })
        try XCTAssertFalse(dbQueue.read(migrator.hasSchemaChanges))
        try migrator.migrate(dbQueue)
    }
    
    
    func testEraseDatabaseOnSchemaChangeDoesNotDeadLockOnWriteTargetQueue() throws {
        dbConfiguration.writeTargetQueue = DispatchQueue(label: "writerTarget")
        let dbQueue = try makeDatabaseQueue()
        
        var migrator = DatabaseMigrator()
        migrator.eraseDatabaseOnSchemaChange = true
        migrator.registerMigration("1", migrate: { _ in })
        try XCTAssertFalse(dbQueue.read(migrator.hasSchemaChanges))
        try migrator.migrate(dbQueue)
        
        migrator.registerMigration("2", migrate: { _ in })
        try XCTAssertFalse(dbQueue.read(migrator.hasSchemaChanges))
        try migrator.migrate(dbQueue)
    }
    
    func testHasSchemaChangesWorksWithReadonlyConfig() throws {
        
        var migrator1 = DatabaseMigrator()
        migrator1.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
            }
        }
        
        
        var migrator2 = DatabaseMigrator()
        migrator2.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
                t.column("score", .integer) 
            }
        }
        
        let dbName = ProcessInfo.processInfo.globallyUniqueString
        let dbQueue = try makeDatabaseQueue(filename: dbName)
        
        try XCTAssertFalse(dbQueue.read(migrator1.hasSchemaChanges))
        try migrator1.migrate(dbQueue)
        try XCTAssertFalse(dbQueue.read(migrator1.hasSchemaChanges))
        try dbQueue.close()
        
        
        dbConfiguration.readonly = true
        let readonlyQueue = try makeDatabaseQueue(filename: dbName)
        
        try XCTAssertFalse(readonlyQueue.read(migrator1.hasSchemaChanges))
        try XCTAssertTrue(readonlyQueue.read(migrator2.hasSchemaChanges))
    }
    
    func testEraseDatabaseOnSchemaChange() throws {
        
        var migrator1 = DatabaseMigrator()
        migrator1.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
            }
        }
        
        
        var migrator2 = DatabaseMigrator()
        migrator2.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
                t.column("score", .integer) 
            }
        }
        migrator2.registerMigration("2") { db in
            try db.execute(sql: "INSERT INTO player (id, name, score) VALUES (NULL, 'Arthur', 1000)")
        }
        
        
        let dbQueue = try makeDatabaseQueue()
        try migrator1.migrate(dbQueue)
        
        
        do {
            try migrator2.migrate(dbQueue)
            XCTFail("Expected DatabaseError")
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
            XCTAssertEqual(error.message, "table player has no column named score")
        }
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1"])
        
        
        migrator2.eraseDatabaseOnSchemaChange = true
        try XCTAssertTrue(dbQueue.read(migrator2.hasSchemaChanges))
        try migrator2.migrate(dbQueue)
        try XCTAssertFalse(dbQueue.read(migrator2.hasSchemaChanges))
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1", "2"])
    }
    
    func testManualEraseDatabaseOnSchemaChange() throws {
        
        var migrator1 = DatabaseMigrator()
        migrator1.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
            }
        }
        
        
        var migrator2 = DatabaseMigrator()
        migrator2.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
                t.column("score", .integer) 
            }
        }
        migrator2.registerMigration("2") { db in
            try db.execute(sql: "INSERT INTO player (id, name, score) VALUES (NULL, 'Arthur', 1000)")
        }
        
        
        let dbQueue = try makeDatabaseQueue()
        try migrator1.migrate(dbQueue)
        
        
        do {
            try migrator2.migrate(dbQueue)
            XCTFail("Expected DatabaseError")
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
            XCTAssertEqual(error.message, "table player has no column named score")
        }
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1"])
        
        
        if try dbQueue.read(migrator2.hasSchemaChanges) {
            try dbQueue.erase()
        }
        try migrator2.migrate(dbQueue)
        try XCTAssertFalse(dbQueue.read(migrator2.hasSchemaChanges))
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1", "2"])
    }

    func testEraseDatabaseOnSchemaChangeWithConfiguration() throws {
        
        var migrator1 = DatabaseMigrator()
        migrator1.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
            }
            try db.execute(sql: "INSERT INTO player (id, name) VALUES (NULL, testFunction())")
        }
        
        
        var migrator2 = DatabaseMigrator()
        migrator2.registerMigration("1") { db in
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text)
                t.column("score", .integer) 
            }
            try db.execute(sql: "INSERT INTO player (id, name, score) VALUES (NULL, testFunction(), 1000)")
        }
        migrator2.registerMigration("2") { db in
            try db.execute(sql: "INSERT INTO player (id, name, score) VALUES (NULL, testFunction(), 2000)")
        }
        
        
        dbConfiguration.prepareDatabase { db in
            let function = DatabaseFunction("testFunction", argumentCount: 0, pure: true) { _ in "Arthur" }
            db.add(function: function)
        }
        let dbQueue = try makeDatabaseQueue()
        try migrator1.migrate(dbQueue)
        
        
        do {
            try migrator2.migrate(dbQueue)
            XCTFail("Expected DatabaseError")
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
            XCTAssertEqual(error.message, "table player has no column named score")
        }
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1"])
        
        
        migrator2.eraseDatabaseOnSchemaChange = true
        try XCTAssertTrue(dbQueue.read(migrator2.hasSchemaChanges))
        try migrator2.migrate(dbQueue)
        try XCTAssertFalse(dbQueue.read(migrator2.hasSchemaChanges))
        try XCTAssertEqual(dbQueue.read(migrator2.appliedMigrations), ["1", "2"])
    }
    
    func testEraseDatabaseOnSchemaChangeDoesNotEraseDatabaseOnAddedMigration() throws {
        var migrator = DatabaseMigrator()
        migrator.eraseDatabaseOnSchemaChange = true
        
        let mutex = Mutex(0)
        migrator.registerMigration("1") { db in
            let value = mutex.increment()
            try db.execute(sql: """
                CREATE TABLE t1(id INTEGER PRIMARY KEY);
                INSERT INTO t1(id) VALUES (?)
                """, arguments: [value])
        }
        
        let dbQueue = try makeDatabaseQueue()
        
        
        try migrator.migrate(dbQueue)
        try XCTAssertEqual(dbQueue.read { try Int.fetchOne($0, sql: "SELECT id FROM t1") }, 1)
        
        
        migrator.registerMigration("2") { db in
            try db.execute(sql: """
                CREATE TABLE t2(id INTEGER PRIMARY KEY);
                """)
        }
        try XCTAssertFalse(dbQueue.read(migrator.hasSchemaChanges))
        try migrator.migrate(dbQueue)
        try XCTAssertEqual(dbQueue.read { try Int.fetchOne($0, sql: "SELECT id FROM t1") }, 1)
        try XCTAssertTrue(dbQueue.read { try $0.tableExists("t2") })
    }
    
    
    func testEraseDatabaseOnSchemaChangeIgnoresInternalSchemaObjects() throws {
        
        var migrator = DatabaseMigrator()
        migrator.eraseDatabaseOnSchemaChange = true
        migrator.registerMigration("1") { db in
            try db.execute(sql: "CREATE TABLE t(id INTEGER PRIMARY KEY)")
        }
        let dbQueue = try makeDatabaseQueue()
        try migrator.migrate(dbQueue)
        
        
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO t DEFAULT VALUES;
                ANALYZE;
                """)
            try XCTAssertTrue(db.tableExists("sqlite_stat1"))
        }
        
        
        try XCTAssertFalse(dbQueue.read(migrator.hasSchemaChanges))
        try migrator.migrate(dbQueue)
        try XCTAssertEqual(dbQueue.read { try Int.fetchOne($0, sql: "SELECT id FROM t") }, 1)
    }
    
    func testEraseDatabaseOnSchemaChangeWithRenamedMigration() throws {
        let dbQueue = try makeDatabaseQueue()
        
        
        var migrator1 = DatabaseMigrator()
        migrator1.registerMigration("1") { db in
            try db.execute(sql: """
                CREATE TABLE t1(id INTEGER PRIMARY KEY);
                INSERT INTO t1(id) VALUES (1)
                """)
        }
        try migrator1.migrate(dbQueue)
        try XCTAssertEqual(dbQueue.read { try Int.fetchOne($0, sql: "SELECT id FROM t1") }, 1)
        
        
        var migrator2 = DatabaseMigrator()
        migrator2.eraseDatabaseOnSchemaChange = true
        migrator2.registerMigration("2") { db in
            try db.execute(sql: """
                CREATE TABLE t1(id INTEGER PRIMARY KEY);
                INSERT INTO t1(id) VALUES (2)
                """)
        }
        try XCTAssertTrue(dbQueue.read(migrator2.hasSchemaChanges))
        try migrator2.migrate(dbQueue)
        try XCTAssertFalse(dbQueue.read(migrator2.hasSchemaChanges))
        try XCTAssertEqual(dbQueue.read { try Int.fetchOne($0, sql: "SELECT id FROM t1") }, 2)
    }
    
    func testMigrations() throws {
        do {
            let migrator = DatabaseMigrator()
            XCTAssertEqual(migrator.migrations, [])
        }
        do {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("foo", migrate: { _ in })
            XCTAssertEqual(migrator.migrations, ["foo"])
        }
        do {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("foo", migrate: { _ in })
            migrator.registerMigration("bar", migrate: { _ in })
            XCTAssertEqual(migrator.migrations, ["foo", "bar"])
        }
    }
    
    func testMigrationForeignKeyChecks() throws {
        let foreignKeyViolation = """
            CREATE TABLE parent(id INTEGER NOT NULL PRIMARY KEY);
            CREATE TABLE child(parentId INTEGER REFERENCES parent(id));
            INSERT INTO child (parentId) VALUES (1);
            """
        let transientForeignKeyViolation = """
            CREATE TABLE parent(id INTEGER NOT NULL PRIMARY KEY);
            CREATE TABLE child(parentId INTEGER REFERENCES parent(id));
            INSERT INTO child (parentId) VALUES (1);
            DELETE FROM child;
            """
        
        
        do {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("A") { db in
                try db.execute(sql: foreignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            do {
                try migrator.migrate(dbQueue)
                XCTFail("Expected error")
            } catch DatabaseError.SQLITE_CONSTRAINT_FOREIGNKEY { }
            try dbQueue.read { try $0.checkForeignKeys() }
        }
        do {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("A", foreignKeyChecks: .immediate) { db in
                try db.execute(sql: foreignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            do {
                try migrator.migrate(dbQueue)
                XCTFail("Expected error")
            } catch DatabaseError.SQLITE_CONSTRAINT_FOREIGNKEY { }
            try dbQueue.read { try $0.checkForeignKeys() }
        }
        
        
        do {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("A") { db in
                try db.execute(sql: transientForeignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            try migrator.migrate(dbQueue)
            try dbQueue.read { try $0.checkForeignKeys() }
        }
        do {
            var migrator = DatabaseMigrator()
            migrator.registerMigration("A", foreignKeyChecks: .immediate) { db in
                try db.execute(sql: transientForeignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            do {
                try migrator.migrate(dbQueue)
                XCTFail("Expected error")
            } catch DatabaseError.SQLITE_CONSTRAINT_FOREIGNKEY { }
            try dbQueue.read { try $0.checkForeignKeys() }
        }
    }
    
    func testDisablingDeferredForeignKeyChecks() throws {
        let foreignKeyViolation = """
            CREATE TABLE parent(id INTEGER NOT NULL PRIMARY KEY);
            CREATE TABLE child(parentId INTEGER REFERENCES parent(id));
            INSERT INTO child (parentId) VALUES (1);
            """
        let transientForeignKeyViolation = """
            CREATE TABLE parent(id INTEGER NOT NULL PRIMARY KEY);
            CREATE TABLE child(parentId INTEGER REFERENCES parent(id));
            INSERT INTO child (parentId) VALUES (1);
            DELETE FROM child;
            """
        
        
        do {
            var migrator = DatabaseMigrator().disablingDeferredForeignKeyChecks()
            migrator.registerMigration("A") { db in
                try db.execute(sql: foreignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            try migrator.migrate(dbQueue)
            do {
                
                try dbQueue.read { try $0.checkForeignKeys() }
                XCTFail("Expected foreign key violation")
            } catch DatabaseError.SQLITE_CONSTRAINT_FOREIGNKEY { }
        }
        do {
            var migrator = DatabaseMigrator().disablingDeferredForeignKeyChecks()
            migrator.registerMigration("A", foreignKeyChecks: .immediate) { db in
                try db.execute(sql: foreignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            do {
                try migrator.migrate(dbQueue)
                XCTFail("Expected error")
            } catch DatabaseError.SQLITE_CONSTRAINT_FOREIGNKEY { }
            try dbQueue.read { try $0.checkForeignKeys() }
        }
        
        
        do {
            var migrator = DatabaseMigrator().disablingDeferredForeignKeyChecks()
            migrator.registerMigration("A") { db in
                try db.execute(sql: transientForeignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            try migrator.migrate(dbQueue)
            try dbQueue.read { try $0.checkForeignKeys() }
        }
        do {
            var migrator = DatabaseMigrator().disablingDeferredForeignKeyChecks()
            migrator.registerMigration("A", foreignKeyChecks: .immediate) { db in
                try db.execute(sql: transientForeignKeyViolation)
            }
            let dbQueue = try makeDatabaseQueue()
            do {
                try migrator.migrate(dbQueue)
                XCTFail("Expected error")
            } catch DatabaseError.SQLITE_CONSTRAINT_FOREIGNKEY { }
            try dbQueue.read { try $0.checkForeignKeys() }
        }
    }
    
    func test_disablingDeferredForeignKeyChecks_applies_to_newly_registered_migrations_only() throws {
        let foreignKeyViolation = """
            CREATE TABLE parent(id INTEGER NOT NULL PRIMARY KEY);
            CREATE TABLE child(parentId INTEGER REFERENCES parent(id));
            INSERT INTO child (parentId) VALUES (1);
            """
        
        var migrator = DatabaseMigrator()
        migrator.registerMigration("A") { db in
            try db.execute(sql: foreignKeyViolation)
        }
        migrator = migrator.disablingDeferredForeignKeyChecks()
        migrator.registerMigration("B") { db in
            XCTFail("Should not run")
        }
        let dbQueue = try makeDatabaseQueue()
        do {
            try migrator.migrate(dbQueue)
            XCTFail("Expected error")
        } catch DatabaseError.SQLITE_CONSTRAINT_FOREIGNKEY { }
    }
    
    func test_schemaSource_is_disabled_during_migrations() throws {
        struct SchemaSource: DatabaseSchemaSource {
            func columnsForPrimaryKey(_ db: Database, inView view: DatabaseObjectID) throws -> [String]? {
                ["id"]
            }
        }
        
        dbConfiguration.schemaSource = SchemaSource()
        let dbQueue = try makeDatabaseQueue()
        var migrator = DatabaseMigrator()
        
        do {
            migrator.registerMigration("A") { db in
                try db.execute(sql: "CREATE VIEW myView as SELECT 1 AS id")
                
                XCTAssertNil(db.schemaSource)
                XCTAssertThrowsError(try db.primaryKey("myView"))
            }
            try migrator.migrate(dbQueue)
        }
        
        try dbQueue.inDatabase { db in
            
            XCTAssertNotNil(db.schemaSource)
            XCTAssertNoThrow(try db.primaryKey("myView"))
        }
        
        do {
            migrator.registerMigration("B") { db in
                
                XCTAssertNil(db.schemaSource)
                XCTAssertThrowsError(try db.primaryKey("myView"))
            }
            try migrator.migrate(dbQueue)
        }
    }
    
    func test_schemaSource_can_be_restored_during_migrations() throws {
        struct SchemaSource: DatabaseSchemaSource {
            func columnsForPrimaryKey(_ db: Database, inView view: DatabaseObjectID) throws -> [String]? {
                ["id"]
            }
        }
        
        dbConfiguration.schemaSource = SchemaSource()
        let dbQueue = try makeDatabaseQueue()
        var migrator = DatabaseMigrator()
        
        migrator.registerMigration("A") { db in
            try db.execute(sql: "CREATE VIEW myView as SELECT 1 AS id")
            try db.withSchemaSource(SchemaSource()) {
                XCTAssertNoThrow(try db.primaryKey("myView"))
            }
        }
        try migrator.migrate(dbQueue)
    }
    
    func test_merged_migrations_named_like_the_last() throws {
        
        var oldMigrator = DatabaseMigrator()
        oldMigrator.registerMigration("v1") { db in
            try db.execute(sql: "CREATE TABLE t1(a)")
        }
        oldMigrator.registerMigration("v2") { db in
            try db.execute(sql: "CREATE TABLE t2(a)")
        }
        oldMigrator.registerMigration("v3") { db in
            try db.execute(sql: "CREATE TABLE t3(a)")
        }
        oldMigrator.registerMigration("v4") { db in
            try db.execute(sql: "CREATE TABLE t4(a)")
        }
        oldMigrator.registerMigration("v5") { db in
            try db.execute(sql: "CREATE TABLE t5(a)")
        }
        
        
        var newMigrator = DatabaseMigrator()
        newMigrator.registerMigration("v1") { db in
            try db.execute(sql: "CREATE TABLE t1(a)")
        }
        newMigrator.registerMigration("v4", merging: ["v2", "v3"]) { db, appliedIDs in
            if !appliedIDs.contains("v2") {
                try db.execute(sql: "CREATE TABLE t2(a)")
            }
            if !appliedIDs.contains("v3") {
                try db.execute(sql: "CREATE TABLE t3(a)")
            }
            try db.execute(sql: "CREATE TABLE t4(a)")
        }
        newMigrator.registerMigration("v5") { db in
            try db.execute(sql: "CREATE TABLE t5(a)")
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v1")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v2")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v3")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }

        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v4")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v5")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
    }
    
    func test_merged_migrations_named_like_the_last_that_includes_itself_in_the_list_of_merged_migrations() throws {
        
        var oldMigrator = DatabaseMigrator()
        oldMigrator.registerMigration("v1") { db in
            try db.execute(sql: "CREATE TABLE t1(a)")
        }
        oldMigrator.registerMigration("v2") { db in
            try db.execute(sql: "CREATE TABLE t2(a)")
        }
        oldMigrator.registerMigration("v3") { db in
            try db.execute(sql: "CREATE TABLE t3(a)")
        }
        oldMigrator.registerMigration("v4") { db in
            try db.execute(sql: "CREATE TABLE t4(a)")
        }
        oldMigrator.registerMigration("v5") { db in
            try db.execute(sql: "CREATE TABLE t5(a)")
        }
        
        
        var newMigrator = DatabaseMigrator()
        newMigrator.registerMigration("v1") { db in
            try db.execute(sql: "CREATE TABLE t1(a)")
        }
        
        newMigrator.registerMigration("v4", merging: ["v2", "v3", "v4"]) { db, appliedIDs in
            if !appliedIDs.contains("v2") {
                try db.execute(sql: "CREATE TABLE t2(a)")
            }
            if !appliedIDs.contains("v3") {
                try db.execute(sql: "CREATE TABLE t3(a)")
            }
            try db.execute(sql: "CREATE TABLE t4(a)")
        }
        newMigrator.registerMigration("v5") { db in
            try db.execute(sql: "CREATE TABLE t5(a)")
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v1")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v2")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v3")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }

        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v4")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v5")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
    }
    
    func test_merged_migrations_with_a_new_name() throws {
        
        var oldMigrator = DatabaseMigrator()
        oldMigrator.registerMigration("v1") { db in
            try db.execute(sql: "CREATE TABLE t1(a)")
        }
        oldMigrator.registerMigration("v2") { db in
            try db.execute(sql: "CREATE TABLE t2(a)")
        }
        oldMigrator.registerMigration("v3") { db in
            try db.execute(sql: "CREATE TABLE t3(a)")
        }
        oldMigrator.registerMigration("v4") { db in
            try db.execute(sql: "CREATE TABLE t4(a)")
        }
        oldMigrator.registerMigration("v5") { db in
            try db.execute(sql: "CREATE TABLE t5(a)")
        }
        
        
        var newMigrator = DatabaseMigrator()
        newMigrator.registerMigration("v1") { db in
            try db.execute(sql: "CREATE TABLE t1(a)")
        }
        newMigrator.registerMigration("v4bis", merging: ["v2", "v3", "v4"]) { db, appliedIDs in
            if !appliedIDs.contains("v2") {
                try db.execute(sql: "CREATE TABLE t2(a)")
            }
            if !appliedIDs.contains("v3") {
                try db.execute(sql: "CREATE TABLE t3(a)")
            }
            if !appliedIDs.contains("v4") {
                try db.execute(sql: "CREATE TABLE t4(a)")
            }
        }
        newMigrator.registerMigration("v5") { db in
            try db.execute(sql: "CREATE TABLE t5(a)")
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4bis", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v1")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4bis", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v2")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4bis", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v3")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4bis", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }

        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v4")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4bis", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
        
        do {
            let dbQueue = try makeDatabaseQueue()
            try oldMigrator.migrate(dbQueue, upTo: "v5")
            
            try newMigrator.migrate(dbQueue)
            try dbQueue.read { db in
                try XCTAssertEqual(newMigrator.appliedIdentifiers(db), ["v1", "v4bis", "v5"])
                try XCTAssertTrue(String
                    .fetchSet(db, sql: "SELECT name FROM sqlite_master")
                    .isSuperset(of: ["t1", "t2", "t3", "t4", "t5"]))
            }
        }
    }
}
