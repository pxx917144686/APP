#if canImport(Combine)
import Combine
#endif
import Foundation











































public struct DatabaseMigrator: Sendable {
    
    public enum ForeignKeyChecks: Sendable {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        case deferred
        
        
        
        
        
        
        case immediate
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var eraseDatabaseOnSchemaChange = false
    private var defersForeignKeyChecks = true
    private var _migrations: OrderedDictionary<String, Migration> = [:]
    
    
    public init() {
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func disablingDeferredForeignKeyChecks() -> DatabaseMigrator {
        with { $0.defersForeignKeyChecks = false }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public mutating func registerMigration(
        _ identifier: String,
        foreignKeyChecks: ForeignKeyChecks = .deferred,
        migrate: @escaping @Sendable (Database) throws -> Void)
    {
        registerMigration(identifier, foreignKeyChecks: foreignKeyChecks, merging: []) { db, ids in
            precondition(ids.isEmpty)
            try migrate(db)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public mutating func registerMigration(
        _ identifier: String,
        foreignKeyChecks: ForeignKeyChecks = .deferred,
        merging mergedIdentifiers: Set<String> = [],
        migrate: @escaping @Sendable (_ db: Database, _ appliedIdentifiers: Set<String>) throws -> Void)
    {
        let migrationChecks: Migration.ForeignKeyChecks
        switch foreignKeyChecks {
        case .deferred:
            if defersForeignKeyChecks {
                migrationChecks = .deferred
            } else {
                migrationChecks = .disabled
            }
        case .immediate:
            migrationChecks = .immediate
        }
        
        
        
        
        var mergedIdentifiers = mergedIdentifiers
        mergedIdentifiers.remove(identifier)
        
        registerMigration(Migration(
            identifier: identifier,
            mergedIdentifiers: mergedIdentifiers,
            foreignKeyChecks: migrationChecks,
            migrate: migrate))
    }
    
    
    
    
    
    
    
    
    public func migrate(_ writer: any DatabaseWriter) throws {
        guard let lastMigrationIdentifier = _migrations.keys.last else {
            return
        }
        try migrate(writer, upTo: lastMigrationIdentifier)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func migrate(_ writer: any DatabaseWriter, upTo targetIdentifier: String) throws {
        try writer.barrierWriteWithoutTransaction { db in
            try migrate(db, upTo: targetIdentifier)
        }
    }
    
    
    
    
    
    
    
    
    public func asyncMigrate(
        _ writer: any DatabaseWriter,
        completion: @escaping @Sendable (Result<Database, Error>) -> Void)
    {
        writer.asyncBarrierWriteWithoutTransaction { dbResult in
            do {
                let db = try dbResult.get()
                if let lastMigrationIdentifier = _migrations.keys.last {
                    try migrate(db, upTo: lastMigrationIdentifier)
                }
                completion(.success(db))
            } catch {
                completion(.failure(error))
            }
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func hasSchemaChanges(_ db: Database) throws -> Bool {
        let appliedIdentifiers = try appliedIdentifiers(db)
        let knownIdentifiers = Set(_migrations.keys)
        if !appliedIdentifiers.isSubset(of: knownIdentifiers) {
            
            return true
        }
        
        if let lastAppliedIdentifier = _migrations.keys
            .last(where: { appliedIdentifiers.contains($0) })
        {
            
            
            
            
            
            let tmpSchema = try {
                
                
                var tmpConfig = db.configuration
                tmpConfig.readonly = false 
                tmpConfig.targetQueue = nil 
                tmpConfig.writeTargetQueue = nil 
                tmpConfig.label = "GRDB.DatabaseMigrator.temporary"
                
                
                
                
                
                
                
                
                
                
                
                
                let tmpURL = URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent(ProcessInfo.processInfo.globallyUniqueString)
                defer {
                    try? FileManager().removeItem(at: tmpURL)
                }
                let tmpDatabase = try DatabaseQueue(path: tmpURL.path, configuration: tmpConfig)
                return try tmpDatabase.writeWithoutTransaction { db in
                    try runMigrations(db, upTo: lastAppliedIdentifier)
                    return try db.schema(.main)
                }
            }()
            
            
            func isUserObject(_ object: SchemaObject) -> Bool {
                !Database.isSQLiteInternalTable(object.name) && !Database.isGRDBInternalTable(object.name)
            }
            let tmpUserSchema = tmpSchema.filter(isUserObject)
            let userSchema = try db.schema(.main).filter(isUserObject)
            if userSchema != tmpUserSchema {
                return true
            }
        }
        
        return false
    }
    
    
    
    
    
    public var migrations: [String] {
        _migrations.keys
    }
    
    
    
    
    
    
    public func appliedMigrations(_ db: Database) throws -> [String] {
        let appliedIdentifiers = try self.appliedIdentifiers(db)
        return _migrations.keys.filter { appliedIdentifiers.contains($0) }
    }
    
    
    
    
    
    public func appliedIdentifiers(_ db: Database) throws -> Set<String> {
        do {
            return try String.fetchSet(db, sql: "SELECT identifier FROM grdb_migrations")
        } catch {
            
            if (try? !db.tableExists("grdb_migrations")) ?? false {
                return []
            }
            throw error
        }
    }
    
    
    
    
    
    
    
    
    
    public func completedMigrations(_ db: Database) throws -> [String] {
        let appliedIdentifiers = try appliedMigrations(db)
        let knownIdentifiers = _migrations.keys
        return zip(appliedIdentifiers, knownIdentifiers)
            .prefix(while: { (applied: String, known: String) in applied == known })
            .map { $0.0 }
    }
    
    
    
    
    
    
    public func hasCompletedMigrations(_ db: Database) throws -> Bool {
        try completedMigrations(db).last == _migrations.keys.last
    }
    
    
    
    
    
    
    
    
    
    public func hasBeenSuperseded(_ db: Database) throws -> Bool {
        let appliedIdentifiers = try self.appliedIdentifiers(db)
        let knownIdentifiers = _migrations.keys
        return appliedIdentifiers.contains { !knownIdentifiers.contains($0) }
    }
    
    
    
    private struct Execution {
        enum Mode {
            case run(mergedIdentifiers: Set<String>)
            case deleteMergedIdentifiers
        }
        
        var migration: Migration
        var mode: Mode
    }
    
    private mutating func registerMigration(_ migration: Migration) {
        GRDBPrecondition(
            _migrations[migration.identifier] == nil,
            "already registered migration: \(String(reflecting: migration.identifier))")
        _migrations.appendValue(migration, forKey: migration.identifier)
    }
    
    
    private func unappliedExecutions(upTo targetIdentifier: String, appliedIdentifiers: Set<String>) -> [Execution] {
        var executions: [Execution] = []
        var foundTarget = false
        
        for (identifier, migration) in _migrations {
            if appliedIdentifiers.contains(identifier) {
                if !migration.mergedIdentifiers.isDisjoint(with: appliedIdentifiers) {
                    
                    executions.append(Execution(migration: migration, mode: .deleteMergedIdentifiers))
                }
            } else {
                
                let appliedMergedIdentifiers = migration.mergedIdentifiers.intersection(appliedIdentifiers)
                executions.append(Execution(
                    migration: migration,
                    mode: .run(mergedIdentifiers: appliedMergedIdentifiers)
                ))
            }
            
            if identifier == targetIdentifier {
                foundTarget = true
                break
            }
        }
        
        
        GRDBPrecondition(
            foundTarget,
            "undefined migration: \(String(reflecting: targetIdentifier))")
        
        return executions
    }
    
    private func runMigrations(_ db: Database, upTo targetIdentifier: String) throws {
        try db.execute(sql: "CREATE TABLE IF NOT EXISTS grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)")
        
        
        let appliedMigrations = try self.appliedMigrations(db) 
        if let targetIndex = _migrations.keys.firstIndex(of: targetIdentifier),
           let lastAppliedMigration = appliedMigrations.last,
           let lastAppliedIndex = _migrations.keys.firstIndex(of: lastAppliedMigration),
           targetIndex < lastAppliedIndex
        {
            fatalError("database is already migrated beyond migration \(String(reflecting: targetIdentifier))")
        }
        
        let appliedIdentifiers = try self.appliedIdentifiers(db) 
        let unappliedExecutions = self.unappliedExecutions(
            upTo: targetIdentifier,
            appliedIdentifiers: appliedIdentifiers)
        
        if unappliedExecutions.isEmpty {
            return
        }
        
        for execution in unappliedExecutions {
            switch execution.mode {
            case .run(let mergedIdentifiers):
                try execution.migration.run(db, mergedIdentifiers: mergedIdentifiers)
            case .deleteMergedIdentifiers:
                try execution.migration.deleteMergedIdentifiers(db)
            }
        }
    }
    
    private func migrate(_ db: Database, upTo targetIdentifier: String) throws {
        if eraseDatabaseOnSchemaChange {
            var needsErase = false
            try db.inTransaction(.deferred) {
                needsErase = try hasSchemaChanges(db)
                return .commit
            }
            if needsErase {
                try db.erase()
            }
        }
        
        
        try runMigrations(db, upTo: targetIdentifier)
    }
}

extension DatabaseMigrator: Refinable { }

#if canImport(Combine)
extension DatabaseMigrator {
    
    
    
    
    
    
    
    
    
    
    public func migratePublisher(
        _ writer: any DatabaseWriter,
        receiveOn scheduler: some Combine.Scheduler = DispatchQueue.main)
    -> DatabasePublishers.Migrate
    {
        DatabasePublishers.Migrate(
            upstream: OnDemandFuture { promise in
                self.asyncMigrate(writer) { dbResult in
                    promise(dbResult.map { _ in })
                }
            }
            .receiveValues(on: scheduler)
            .eraseToAnyPublisher()
        )
    }
}

extension DatabasePublishers {
    
    
    
    
    
    public struct Migrate: Publisher {
        public typealias Output = Void
        public typealias Failure = Error
        
        fileprivate let upstream: AnyPublisher<Void, Error>
        
        public func receive<S>(subscriber: S) where S: Subscriber, Self.Failure == S.Failure, Self.Output == S.Input {
            upstream.receive(subscriber: subscriber)
        }
    }
}
#endif
