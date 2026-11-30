











public final class ForeignKeyDefinition {
    enum Indexing {
        case index
        case unique
    }
    
    var name: String
    var table: String?
    var deleteAction: Database.ForeignKeyAction?
    var updateAction: Database.ForeignKeyAction?
    var indexing: Indexing?
    var isDeferred: Bool
    var notNullConflictResolution: Database.ConflictResolution?
    
    init(
        name: String,
        table: String?,
        deleteAction: Database.ForeignKeyAction?,
        updateAction: Database.ForeignKeyAction?,
        isIndexed: Bool,
        isDeferred: Bool)
    {
        self.name = name
        self.table = table
        self.deleteAction = deleteAction
        self.updateAction = updateAction
        self.indexing = isIndexed ? .index : nil
        self.isDeferred = isDeferred
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @discardableResult
    public func notNull(onConflict conflictResolution: Database.ConflictResolution? = nil) -> Self {
        notNullConflictResolution = conflictResolution ?? .abort
        return self
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @discardableResult
    public func unique() -> Self {
        indexing = .unique
        return self
    }
    
    func primaryKey(_ db: Database) throws -> SQLPrimaryKeyDescriptor {
        if let table {
            return try SQLPrimaryKeyDescriptor.find(db, table: table)
        }
        
        if try db.tableExists(name) {
            return try SQLPrimaryKeyDescriptor.find(db, table: name)
        }
        
        let pluralizedName = name.pluralized
        if try db.tableExists(pluralizedName) {
            return try SQLPrimaryKeyDescriptor.find(db, table: pluralizedName)
        }
        
        throw DatabaseError.noSuchTable(name)
    }
}



@available(*, unavailable)
extension ForeignKeyDefinition: Sendable { }
