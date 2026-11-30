






























































































































public protocol MutablePersistableRecord: EncodableRecord, TableRecord {
    
    
    
    
    
    
    
    static var persistenceConflictPolicy: PersistenceConflictPolicy { get }
    
    
    
    
    
    
    
    
    mutating func willInsert(_ db: Database) throws
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func aroundInsert(_ db: Database, insert: () throws -> InsertionSuccess) throws
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    mutating func didInsert(_ inserted: InsertionSuccess)
    
    
    
    
    
    
    
    
    
    func willUpdate(_ db: Database, columns: Set<String>) throws
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func aroundUpdate(_ db: Database, columns: Set<String>, update: () throws -> PersistenceSuccess) throws
    
    
    
    
    
    
    func didUpdate(_ updated: PersistenceSuccess)
    
    
    
    
    
    
    
    
    func willSave(_ db: Database) throws
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func aroundSave(_ db: Database, save: () throws -> PersistenceSuccess) throws
    
    
    
    
    
    
    func didSave(_ saved: PersistenceSuccess)
    
    
    
    
    
    
    
    
    func willDelete(_ db: Database) throws
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func aroundDelete(_ db: Database, delete: () throws -> Bool) throws
    
    
    
    
    
    
    func didDelete(deleted: Bool)
}

extension MutablePersistableRecord {
    public static var persistenceConflictPolicy: PersistenceConflictPolicy {
        PersistenceConflictPolicy(insert: .abort, update: .abort)
    }
    
    
    @usableFromInline
    func persistenceCallbackMisuse(_ callbackName: String) throws -> Never {
        let message = """
            Incorrect implementation of the `\(Self.self).\(callbackName)` persistence callback: \
            the action function was not called, or its error was not rethrown.
            """
        
        
        
        throw DatabaseError(
            resultCode: .SQLITE_MISUSE,
            message: message)
    }
}



extension MutablePersistableRecord {
    
    
    
    
    
    public func exists(_ db: Database) throws -> Bool {
        guard let statement = try DAO(db, self).existsStatement() else {
            
            return false
        }
        return try Bool.fetchOne(statement)!
    }
}







public struct PersistenceConflictPolicy: Sendable {
    
    public let conflictResolutionForInsert: Database.ConflictResolution
    
    
    public let conflictResolutionForUpdate: Database.ConflictResolution
    
    
    public init(insert: Database.ConflictResolution = .abort, update: Database.ConflictResolution = .abort) {
        self.conflictResolutionForInsert = insert
        self.conflictResolutionForUpdate = update
    }
}






















public struct InsertionSuccess {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var rowID: Int64
    
    
    public var rowIDColumn: String?
    
    
    
    
    
    
    public var persistenceContainer: PersistenceContainer
}


public struct PersistenceSuccess {
    
    
    
    
    
    public var persistenceContainer: PersistenceContainer
    
    init(persistenceContainer: PersistenceContainer) {
        self.persistenceContainer = persistenceContainer
    }
    
    @usableFromInline
    init(_ inserted: InsertionSuccess) {
        self.init(persistenceContainer: inserted.persistenceContainer)
    }
}
