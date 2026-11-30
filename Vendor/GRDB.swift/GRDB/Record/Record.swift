








































open class Record {
    
    
    
    
    public init() { }
    
    
    public required init(row: Row) throws {
        if row.isFetched {
            
            
            
            
            
            referenceRow = row.copy()
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open class var databaseTableName: String {
        
        fatalError("subclass must override")
    }
    
    open class var persistenceConflictPolicy: PersistenceConflictPolicy {
        PersistenceConflictPolicy(insert: .abort, update: .abort)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open class var databaseSelection: [any SQLSelectable] {
        [.allColumns]
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open func encode(to container: inout PersistenceContainer) throws { }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var hasDatabaseChanges: Bool {
        do {
            return try databaseChangesIterator().next() != nil
        } catch {
            
            return true
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var databaseChanges: [String: DatabaseValue?] {
        get throws {
            try Dictionary(uniqueKeysWithValues: databaseChangesIterator())
        }
    }
    
    
    private func setHasDatabaseChanges() {
        referenceRow = nil
    }
    
    
    private func resetDatabaseChanges() throws {
        referenceRow = try Row(self)
    }
    
    
    private func resetDatabaseChanges(with persistenceContainer: PersistenceContainer) {
        referenceRow = Row(persistenceContainer)
    }
    
    
    
    private func databaseChangesIterator() throws -> AnyIterator<(String, DatabaseValue?)> {
        let oldRow = referenceRow
        var newValueIterator = try PersistenceContainer(self).makeIterator()
        return AnyIterator {
            
            while let (column, newDbValue) = newValueIterator.next() {
                guard let oldRow, let oldDbValue: DatabaseValue = oldRow[column] else {
                    return (column, nil)
                }
                if newDbValue != oldDbValue {
                    return (column, oldDbValue)
                }
            }
            return nil
        }
    }
    
    
    
    var referenceRow: Row?
    
    
    
    
    
    
    
    
    
    open func willInsert(_ db: Database) throws { }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open func aroundInsert(_ db: Database, insert: () throws -> InsertionSuccess) throws {
        let inserted = try insert()
        resetDatabaseChanges(with: inserted.persistenceContainer)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open func didInsert(_ inserted: InsertionSuccess) { }
    
    
    
    
    
    
    
    
    open func willUpdate(_ db: Database, columns: Set<String>) throws { }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open func aroundUpdate(_ db: Database, columns: Set<String>, update: () throws -> PersistenceSuccess) throws {
        let updated = try update()
        resetDatabaseChanges(with: updated.persistenceContainer)
    }
    
    
    
    
    
    
    
    open func didUpdate(_ updated: PersistenceSuccess) { }
    
    
    
    
    
    
    
    open func willSave(_ db: Database) throws { }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open func aroundSave(_ db: Database, save: () throws -> PersistenceSuccess) throws {
        _ = try save()
    }
    
    
    
    
    
    
    
    open func didSave(_ saved: PersistenceSuccess) { }

    
    
    
    
    
    
    open func willDelete(_ db: Database) throws { }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    open func aroundDelete(_ db: Database, delete: () throws -> Bool) throws {
        _ = try delete()
        setHasDatabaseChanges()
    }
    
    
    
    
    
    
    
    open func didDelete(deleted: Bool) { }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @discardableResult
    public final func updateChanges(_ db: Database) throws -> Bool {
        let changedColumns = try Set(databaseChanges.keys)
        if changedColumns.isEmpty {
            return false
        } else {
            try update(db, columns: changedColumns)
            return true
        }
    }
}

extension Record: TableRecord { }
extension Record: PersistableRecord { }
extension Record: FetchableRecord { }




@available(*, unavailable)
extension Record: Sendable { }
