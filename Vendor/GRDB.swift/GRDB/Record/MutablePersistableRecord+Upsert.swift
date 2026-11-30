

extension MutablePersistableRecord {
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @inlinable 
    public mutating func upsert(_ db: Database) throws {
        try willSave(db)
        
        var saved: PersistenceSuccess?
        try aroundSave(db) {
            let inserted = try upsertWithCallbacks(db)
            saved = PersistenceSuccess(inserted)
            return saved!
        }
        
        guard let saved else {
            try persistenceCallbackMisuse("aroundSave")
        }
        didSave(saved)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @inlinable 
    public mutating func upsertAndFetch(
        _ db: Database,
        onConflict conflictTarget: [String] = [],
        updating strategy: UpsertUpdateStrategy = .allColumns,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])? = nil)
    throws -> Self
    where Self: FetchableRecord
    {
        try upsertAndFetch(
            db, as: Self.self, onConflict: conflictTarget,
            updating: strategy, doUpdate: assignments)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @inlinable 
    public mutating func upsertAndFetch<T: FetchableRecord & TableRecord>(
        _ db: Database,
        as returnedType: T.Type,
        onConflict conflictTarget: [String] = [],
        updating strategy: UpsertUpdateStrategy = .allColumns,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])? = nil)
    throws -> T
    {
        try willSave(db)
        
        var success: (inserted: InsertionSuccess, returned: T)?
        try aroundSave(db) {
            success = try upsertAndFetchWithCallbacks(
                db, onConflict: conflictTarget,
                updating: strategy, doUpdate: assignments,
                selection: T.databaseSelection,
                decode: { try T(row: $0) })
            return PersistenceSuccess(success!.inserted)
        }
        
        guard let success else {
            try persistenceCallbackMisuse("aroundSave")
        }
        didSave(PersistenceSuccess(success.inserted))
        return success.returned
    }
#else
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @inlinable 
    @available(iOS 15, macOS 12, tvOS 15, watchOS 8, *) 
    public mutating func upsert(_ db: Database) throws {
        try willSave(db)
        
        var saved: PersistenceSuccess?
        try aroundSave(db) {
            let inserted = try upsertWithCallbacks(db)
            saved = PersistenceSuccess(inserted)
            return saved!
        }
        
        guard let saved else {
            try persistenceCallbackMisuse("aroundSave")
        }
        didSave(saved)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @inlinable 
    @available(iOS 15, macOS 12, tvOS 15, watchOS 8, *) 
    public mutating func upsertAndFetch(
        _ db: Database,
        onConflict conflictTarget: [String] = [],
        updating strategy: UpsertUpdateStrategy = .allColumns,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])? = nil)
    throws -> Self
    where Self: FetchableRecord
    {
        try upsertAndFetch(
            db, as: Self.self, onConflict: conflictTarget,
            updating: strategy, doUpdate: assignments)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @inlinable 
    @available(iOS 15, macOS 12, tvOS 15, watchOS 8, *) 
    public mutating func upsertAndFetch<T: FetchableRecord & TableRecord>(
        _ db: Database,
        as returnedType: T.Type,
        onConflict conflictTarget: [String] = [],
        updating strategy: UpsertUpdateStrategy = .allColumns,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])? = nil)
    throws -> T
    {
        try willSave(db)
        
        var success: (inserted: InsertionSuccess, returned: T)?
        try aroundSave(db) {
            success = try upsertAndFetchWithCallbacks(
                db, onConflict: conflictTarget,
                updating: strategy, doUpdate: assignments,
                selection: T.databaseSelection,
                decode: { try T(row: $0) })
            return PersistenceSuccess(success!.inserted)
        }
        
        guard let success else {
            try persistenceCallbackMisuse("aroundSave")
        }
        didSave(PersistenceSuccess(success.inserted))
        return success.returned
    }
#endif
}



extension MutablePersistableRecord {
    @inlinable 
    mutating func upsertWithCallbacks(_ db: Database)
    throws -> InsertionSuccess
    {
        try upsertWithCallbacks(
            db, onConflict: [],
            updating: .allColumns,
            doUpdate: nil)
    }
    
    @inlinable 
    mutating func upsertAndFetchWithCallbacks<T>(
        _ db: Database,
        onConflict conflictTarget: [String],
        updating strategy: UpsertUpdateStrategy,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])?,
        selection: [any SQLSelectable],
        decode: (Row) throws -> T)
    throws -> (InsertionSuccess, T)
    {
        try willInsert(db)
        
        var success: (inserted: InsertionSuccess, returned: T)?
        try aroundInsert(db) {
            success = try upsertAndFetchWithoutCallbacks(
                db, onConflict: conflictTarget,
                updating: strategy, doUpdate: assignments,
                selection: selection,
                decode: decode)
            return success!.inserted
        }
        
        guard let success else {
            try persistenceCallbackMisuse("aroundInsert")
        }
        didInsert(success.inserted)
        return success
    }
    
    @inlinable 
    mutating func upsertWithCallbacks(
        _ db: Database,
        onConflict conflictTarget: [String],
        updating strategy: UpsertUpdateStrategy,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])?
    ) throws -> InsertionSuccess {
        try willInsert(db)
        
        var inserted: InsertionSuccess?
        try aroundInsert(db) {
            inserted = try upsertWithoutCallbacks(
                db, onConflict: conflictTarget,
                updating: strategy, doUpdate: assignments)
            return inserted!
        }
        
        guard let inserted else {
            try persistenceCallbackMisuse("aroundInsert")
        }
        didInsert(inserted)
        return inserted
    }
    
    
    
    @usableFromInline
    func upsertWithoutCallbacks(
        _ db: Database,
        onConflict conflictTarget: [String],
        updating strategy: UpsertUpdateStrategy,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])?)
    throws -> InsertionSuccess
    {
        let primaryKey = try db.primaryKey(Self.databaseTableName)
        
        if primaryKey.tableHasRowID {
            let dao = try DAO(db, self)
            let statement = try dao.upsertStatement(
                db, onConflict: conflictTarget,
                updating: strategy,
                doUpdate: assignments,
                updateCondition: nil,
                returning: [Column.rowID])
            let cursor = try Row.fetchCursor(statement)
            
            
            let rowid: Int64 = try withExtendedLifetime(cursor) { cursor in
                guard let row = try cursor.next() else {
                    throw DatabaseError(message: "Insertion failed")
                }
                
                let rowid: Int64 = row[0]
                
                
                
                
                
                
                
                while try cursor.next() != nil { }
                
                return rowid
            }
            
            
            
            
            var persistenceContainer = dao.persistenceContainer
            let rowIDColumn = dao.primaryKey.rowIDColumn
            if let rowIDColumn {
                persistenceContainer[rowIDColumn] = rowid
            }
            
            let inserted = InsertionSuccess(
                rowID: rowid,
                rowIDColumn: rowIDColumn,
                persistenceContainer: persistenceContainer)
            return inserted
        } else {
            let dao = try DAO(db, self)
            let statement = try dao.upsertStatement(
                db, onConflict: conflictTarget,
                updating: strategy,
                doUpdate: assignments,
                updateCondition: nil,
                returning: [])
            let cursor = try Row.fetchCursor(statement)
            
            
            
            
            
            while try cursor.next() != nil { }

            let inserted = InsertionSuccess(
                rowID: 0, 
                rowIDColumn: nil,
                persistenceContainer: dao.persistenceContainer)
            return inserted
        }
    }
    
    
    
    @usableFromInline
    func upsertAndFetchWithoutCallbacks<T>(
        _ db: Database,
        onConflict conflictTarget: [String],
        updating strategy: UpsertUpdateStrategy,
        doUpdate assignments: ((_ excluded: TableAlias<Self>) -> [ColumnAssignment])?,
        selection: [any SQLSelectable],
        decode: (Row) throws -> T)
    throws -> (InsertionSuccess, T)
    {
        let primaryKey = try db.primaryKey(Self.databaseTableName)
        
        if primaryKey.tableHasRowID {
            
            let selection = selection + [Column.rowID]
            
            let dao = try DAO(db, self)
            let statement = try dao.upsertStatement(
                db, onConflict: conflictTarget,
                updating: strategy,
                doUpdate: assignments,
                updateCondition: nil,
                returning: selection)
            let cursor = try Row.fetchCursor(statement)
            
            
            let (rowid, returned): (Int64, T) = try withExtendedLifetime(cursor) { cursor in
                guard let row = try cursor.next() else {
                    throw DatabaseError(message: "Insertion failed")
                }
                
                
                let rowid: Int64 = row[row.count - 1]
                let returned = try decode(row)
                
                
                
                
                
                
                
                while try cursor.next() != nil { }
                
                return (rowid, returned)
            }
            
            
            
            
            var persistenceContainer = dao.persistenceContainer
            let rowIDColumn = dao.primaryKey.rowIDColumn
            if let rowIDColumn {
                persistenceContainer[rowIDColumn] = rowid
            }
            
            let inserted = InsertionSuccess(
                rowID: rowid,
                rowIDColumn: rowIDColumn,
                persistenceContainer: persistenceContainer)
            return (inserted, returned)
        } else {
            let dao = try DAO(db, self)
            let statement = try dao.upsertStatement(
                db, onConflict: conflictTarget,
                updating: strategy,
                doUpdate: assignments,
                updateCondition: nil,
                returning: selection)
            let cursor = try Row.fetchCursor(statement)
            
            
            let returned: T = try withExtendedLifetime(cursor) { cursor in
                guard let row = try cursor.next() else {
                    throw DatabaseError(message: "Insertion failed")
                }
                
                let returned = try decode(row)
                
                
                
                
                
                
                
                while try cursor.next() != nil { }
                
                return returned
            }
            
            let inserted = InsertionSuccess(
                rowID: 0, 
                rowIDColumn: nil,
                persistenceContainer: dao.persistenceContainer)
            return (inserted, returned)
        }
    }
}
