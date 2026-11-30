#if SQLITE_ENABLE_SNAPSHOT && !SQLITE_DISABLE_SNAPSHOT




final class WALSnapshotTransaction: @unchecked Sendable {
    
    
    private struct DatabaseAccess {
        let reader: SerializedDatabase
        let release: @Sendable (_ isInsideTransaction: Bool) -> Void
        
        
        func commitAndRelease() {
            
            
            let isInsideTransaction = reader.reentrantSync(allowingLongLivedTransaction: false) { db in
                
                
                do {
                    try db.commit()
                } catch {
                    try? db.rollback()
                }
                return db.isInsideTransaction
            }
            release(isInsideTransaction)
        }
    }
    
    
    
    private let databaseAccessMutex: Mutex<DatabaseAccess?>
    
    
    let walSnapshot: WALSnapshot
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    init(
        onReader reader: SerializedDatabase,
        release: @escaping @Sendable (_ isInsideTransaction: Bool) -> Void)
    throws
    {
        assert(reader.configuration.readonly)
        let databaseAccess = DatabaseAccess(reader: reader, release: release)
        
        do {
            
            self.walSnapshot = try reader.sync(allowingLongLivedTransaction: true) { db in
                try db.beginTransaction(.deferred)
                
                
                try db.clearSchemaCacheIfNeeded()
                return try WALSnapshot(db)
            }
            self.databaseAccessMutex = Mutex(databaseAccess)
        } catch {
            
            databaseAccess.commitAndRelease()
            throw error
        }
    }
    
    deinit {
        close()
    }
    
    
    
    func read<T>(_ value: (Database) throws -> T) throws -> T {
        try databaseAccessMutex.withLock { databaseAccess in
            guard let databaseAccess else {
                throw DatabaseError.snapshotIsLost()
            }
            
            
            return try databaseAccess.reader.sync(value)
        }
    }
    
    
    
    func asyncRead(_ value: @escaping @Sendable (Result<Database, Error>) -> Void) {
        databaseAccessMutex.withLock { databaseAccess in
            guard let databaseAccess else {
                value(.failure(DatabaseError.snapshotIsLost()))
                return
            }
            
            databaseAccess.reader.async { db in
                
                
                if self.databaseAccessMutex.load() == nil {
                    value(.failure(DatabaseError.snapshotIsLost()))
                }
                value(.success(db))
            }
        }
    }
    
    func close() {
        databaseAccessMutex.withLock { databaseAccess in
            databaseAccess?.commitAndRelease()
            databaseAccess = nil
        }
    }
}
#endif
