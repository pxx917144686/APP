
struct Migration: Sendable {
    enum ForeignKeyChecks {
        case deferred
        case immediate
        case disabled
    }
    
    typealias Migrate = @Sendable (_ db: Database, _ mergedIdentifiers: Set<String>) throws -> Void
    
    let identifier: String
    let mergedIdentifiers: Set<String>
    var foreignKeyChecks: ForeignKeyChecks
    
    private let migrate: Migrate
    
    init(
        identifier: String,
        mergedIdentifiers: Set<String>,
        foreignKeyChecks: ForeignKeyChecks,
        migrate: @escaping Migrate
    ) {
        self.identifier = identifier
        self.mergedIdentifiers = mergedIdentifiers
        self.foreignKeyChecks = foreignKeyChecks
        self.migrate = migrate
    }
    
    func run(_ db: Database, mergedIdentifiers: Set<String>) throws {
        
        
        
        try db.withSchemaSource(nil) {
            if try Bool.fetchOne(db, sql: "PRAGMA foreign_keys") ?? false {
                switch foreignKeyChecks {
                case .deferred:
                    try runWithDeferredForeignKeysChecks(db, mergedIdentifiers: mergedIdentifiers)
                case .immediate:
                    try runWithImmediateForeignKeysChecks(db, mergedIdentifiers: mergedIdentifiers)
                case .disabled:
                    try runWithDisabledForeignKeysChecks(db, mergedIdentifiers: mergedIdentifiers)
                }
            } else {
                try runWithImmediateForeignKeysChecks(db, mergedIdentifiers: mergedIdentifiers)
            }
        }
    }
    
    
    func deleteMergedIdentifiers(_ db: Database) throws {
        if mergedIdentifiers.isEmpty == false {
            try db.execute(literal: "DELETE FROM grdb_migrations WHERE identifier IN \(mergedIdentifiers)")
        }
    }
    
    private func runWithImmediateForeignKeysChecks(_ db: Database, mergedIdentifiers: Set<String>) throws {
        try db.inTransaction(.immediate) {
            try migrate(db, mergedIdentifiers)
            try updateAppliedIdentifier(db)
            return .commit
        }
    }
    
    private func runWithDisabledForeignKeysChecks(_ db: Database, mergedIdentifiers: Set<String>) throws {
        try db.execute(sql: "PRAGMA foreign_keys = OFF")
        try throwingFirstError(
            execute: {
                try db.inTransaction(.immediate) {
                    try migrate(db, mergedIdentifiers)
                    try updateAppliedIdentifier(db)
                    return .commit
                }
            },
            finally: {
                try db.execute(sql: "PRAGMA foreign_keys = ON")
            })
    }

    private func runWithDeferredForeignKeysChecks(_ db: Database, mergedIdentifiers: Set<String>) throws {
        
        
        
        
        
        try db.execute(sql: "PRAGMA foreign_keys = OFF")
        
        try throwingFirstError(
            execute: {
                
                try db.inTransaction(.immediate) {
                    try migrate(db, mergedIdentifiers)
                    try updateAppliedIdentifier(db)
                    
                    
                    
                    
                    
                    try db.checkForeignKeys()
                    
                    
                    return .commit
                }
            },
            finally: {
                
                
                try db.execute(sql: "PRAGMA foreign_keys = ON")
            })
    }
    
    private func updateAppliedIdentifier(_ db: Database) throws {
        try deleteMergedIdentifiers(db)
        try db.execute(literal: "INSERT INTO grdb_migrations (identifier) VALUES (\(identifier))")
    }
}
