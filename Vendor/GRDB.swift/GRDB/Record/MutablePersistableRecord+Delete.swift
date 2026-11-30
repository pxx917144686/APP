

extension MutablePersistableRecord {
    @inline(__always)
    @inlinable
    public func willDelete(_ db: Database) throws { }
    
    @inline(__always)
    @inlinable
    public func aroundDelete(_ db: Database, delete: () throws -> Bool) throws {
        _ = try delete()
    }
    
    @inline(__always)
    @inlinable
    public func didDelete(deleted: Bool) { }
}



extension MutablePersistableRecord {
    
    
    
    
    
    @discardableResult
    @inlinable 
    public func delete(_ db: Database) throws -> Bool {
        try willDelete(db)
        
        var deleted: Bool?
        try aroundDelete(db) {
            deleted = try deleteWithoutCallbacks(db)
            return deleted!
        }
        
        guard let deleted else {
            try persistenceCallbackMisuse("aroundDelete")
        }
        didDelete(deleted: deleted)
        return deleted
    }
}



extension MutablePersistableRecord {
    
    @usableFromInline
    func deleteWithoutCallbacks(_ db: Database) throws -> Bool {
        guard let statement = try DAO(db, self).deleteStatement() else {
            
            return false
        }
        var changesCount = 0
        try db.countChanges(&changesCount, forTable: type(of: self).databaseTableName) {
            try statement.execute()
        }
        return changesCount > 0
    }
}
