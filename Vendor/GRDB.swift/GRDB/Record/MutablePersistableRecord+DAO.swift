
final class DAO<Record: MutablePersistableRecord> {
    
    let db: Database
    
    
    
    
    let persistenceContainer: PersistenceContainer
    
    
    let databaseTableName: String
    
    
    let primaryKey: PrimaryKeyInfo
    
    init(_ db: Database, _ record: Record) throws {
        self.db = db
        databaseTableName = type(of: record).databaseTableName
        primaryKey = try db.primaryKey(databaseTableName)
        persistenceContainer = try PersistenceContainer(db, record)
        GRDBPrecondition(!persistenceContainer.isEmpty, "\(type(of: record)): invalid empty persistence container")
    }
    
    func insertStatement(
        _ db: Database,
        onConflict: Database.ConflictResolution,
        returning selection: [any SQLSelectable])
    throws -> Statement
    {
        let query = InsertQuery(
            onConflict: onConflict,
            tableName: databaseTableName,
            insertedColumns: persistenceContainer.columns)
        
        return try makeStatement(
            sql: query.sql,
            checkedArguments: StatementArguments(persistenceContainer.values),
            returning: selection)
    }
    
    func upsertStatement(
        _ db: Database,
        onConflict conflictTargetColumns: [String],
        updating strategy: UpsertUpdateStrategy,
        doUpdate assignments: ((_ excluded: TableAlias<Record>) -> [ColumnAssignment])?,
        updateCondition: ((
            _ existing: TableAlias<Record>,
            _ excluded: TableAlias<Record>
        ) -> any SQLExpressible)? = nil,
        returning selection: [any SQLSelectable])
    throws -> Statement
    {
        
        let insertedColumns = persistenceContainer.columns
        let columnsSQL = insertedColumns.map(\.quotedDatabaseIdentifier).joined(separator: ", ")
        let valuesSQL = databaseQuestionMarks(count: insertedColumns.count)
        var sql = """
            INSERT INTO \(databaseTableName.quotedDatabaseIdentifier) (\(columnsSQL)) \
            VALUES (\(valuesSQL))
            """
        var arguments = StatementArguments(persistenceContainer.values)
        
        
        if conflictTargetColumns.isEmpty {
            sql += " ON CONFLICT"
        } else {
            let targetSQL = conflictTargetColumns
                .map { $0.quotedDatabaseIdentifier }
                .joined(separator: ", ")
            sql += " ON CONFLICT(\(targetSQL))"
        }
        
        
        
        
        
        
        sql += " DO UPDATE SET "
        let excluded = TableAlias<Record>(name: "excluded")
        var assignments = assignments?(excluded) ?? []
        if strategy.contains(.allColumns) {
            let lowercaseExcludedColumns = Set(primaryKey.columns.map { $0.lowercased() })
                .union(conflictTargetColumns.map { $0.lowercased() })
            for column in persistenceContainer.columns {
                let lowercasedColumn = column.lowercased()
                if lowercaseExcludedColumns.contains(lowercasedColumn) {
                    
                    continue
                }
                if assignments.contains(where: { $0.columnName.lowercased() == lowercasedColumn }) {
                    
                    continue
                }
                
                assignments.append(Column(column).set(to: excluded[column]))
            }
        }
        let context = SQLGenerationContext(db)
        let updateSQL = try assignments
            .compactMap { try $0.sql(context) }
            .joined(separator: ", ")
        if updateSQL.isEmpty {
            if !selection.isEmpty {
                
                
                
                
                
                
                
                
                
                
                
                
                
                
                let column = primaryKey.columns[0].quotedDatabaseIdentifier
                sql += "\(column) = \(column)"
            }
        } else {
            sql += updateSQL
            arguments += context.arguments
        }
        
        
        let existing = TableAlias<Record>(name: databaseTableName)
        if let condition = updateCondition?(existing, excluded) {
            let context = SQLGenerationContext(db)
            sql += try " WHERE " + condition.sqlExpression.sql(context)
            arguments += context.arguments
        }
        
        return try makeStatement(
            sql: sql,
            checkedArguments: arguments,
            returning: selection)
    }
    
    
    func updateStatement(
        columns: Set<String>,
        onConflict: Database.ConflictResolution,
        returning selection: [any SQLSelectable])
    throws -> Statement?
    {
        
        let primaryKeyColumns = primaryKey.columns
        let primaryKeyValues = primaryKeyColumns.map {
            persistenceContainer.databaseValue(at: $0)
        }
        if primaryKeyValues.allSatisfy({ $0.isNull }) {
            return nil
        }
        
        
        
        
        let lowercaseUpdatedColumns = Set(columns.map { $0.lowercased() })
            .intersection(persistenceContainer.columns.map { $0.lowercased() })
            .subtracting(primaryKeyColumns.map { $0.lowercased() })
        
        var updatedColumns: [String] = try db
            .columns(in: databaseTableName)
            .map(\.name)
            .filter { lowercaseUpdatedColumns.contains($0.lowercased()) }
        
        if updatedColumns.isEmpty {
            
            
            
            
            
            
            
            
            updatedColumns = primaryKeyColumns
        }
        
        let updatedValues = updatedColumns.map {
            persistenceContainer.databaseValue(at: $0)
        }
        
        let query = UpdateQuery(
            onConflict: onConflict,
            tableName: databaseTableName,
            updatedColumns: updatedColumns,
            conditionColumns: primaryKeyColumns)
        
        return try makeStatement(
            sql: query.sql,
            checkedArguments: StatementArguments(updatedValues + primaryKeyValues),
            returning: selection)
    }
    
    
    func deleteStatement() throws -> Statement? {
        
        let primaryKeyColumns = primaryKey.columns
        let primaryKeyValues = primaryKeyColumns.map {
            persistenceContainer.databaseValue(at: $0)
        }
        if primaryKeyValues.allSatisfy({ $0.isNull }) {
            return nil
        }
        
        let query = DeleteQuery(
            tableName: databaseTableName,
            conditionColumns: primaryKeyColumns)
        let statement = try db.internalCachedStatement(sql: query.sql)
        statement.setUncheckedArguments(StatementArguments(primaryKeyValues))
        return statement
    }
    
    
    func existsStatement() throws -> Statement? {
        
        let primaryKeyColumns = primaryKey.columns
        let primaryKeyValues = primaryKeyColumns.map {
            persistenceContainer.databaseValue(at: $0)
        }
        if primaryKeyValues.allSatisfy({ $0.isNull }) {
            return nil
        }
        
        let query = ExistsQuery(
            tableName: databaseTableName,
            conditionColumns: primaryKeyColumns)
        let statement = try db.internalCachedStatement(sql: query.sql)
        statement.setUncheckedArguments(StatementArguments(primaryKeyValues))
        return statement
    }
    
    
    func recordNotFound() throws -> Never {
        let key = Dictionary(uniqueKeysWithValues: primaryKey.columns.map {
            ($0, persistenceContainer.databaseValue(at: $0))
        })
        throw RecordError.recordNotFound(
            databaseTableName: databaseTableName,
            key: key)
    }
    
    
    private func makeStatement(
        sql: String,
        checkedArguments arguments: StatementArguments,
        returning selection: [any SQLSelectable])
    throws -> Statement
    {
        if selection.isEmpty {
            let statement = try db.internalCachedStatement(sql: sql)
            
            statement.setUncheckedArguments(arguments)
            return statement
        } else {
            
            
            
            
            let alias = TableAliasBase(tableName: databaseTableName)
            let context = SQLGenerationContext(db, aliases: [alias])
            var sql = sql
            var arguments = arguments
            sql += " RETURNING "
            sql += try selection
                .map { try $0.sqlSelection.qualified(with: alias).sql(context) }
                .joined(separator: ", ")
            arguments += context.arguments
            let statement = try db.internalCachedStatement(sql: sql)
            statement.arguments = arguments
            return statement
        }
    }
}



private struct InsertQuery: Hashable {
    let onConflict: Database.ConflictResolution
    let tableName: String
    let insertedColumns: [String]
}

extension InsertQuery {
    private static let cacheLock: ReadWriteLock<[InsertQuery: String]> = ReadWriteLock([:])
    var sql: String {
        if let sql = Self.cacheLock.read({ $0[self] }) {
            return sql
        }
        
        return Self.cacheLock.withLock { cache in
            let columnsSQL = insertedColumns.map(\.quotedDatabaseIdentifier).joined(separator: ", ")
            let valuesSQL = databaseQuestionMarks(count: insertedColumns.count)
            let sql: String
            switch onConflict {
            case .abort:
                sql = """
                INSERT INTO \(tableName.quotedDatabaseIdentifier) (\(columnsSQL)) \
                VALUES (\(valuesSQL))
                """
            default:
                sql = """
                INSERT OR \(onConflict.rawValue) \
                INTO \(tableName.quotedDatabaseIdentifier) (\(columnsSQL)) \
                VALUES (\(valuesSQL))
                """
            }
            
            cache[self] = sql
            return sql
        }
    }
}



private struct UpdateQuery: Hashable {
    let onConflict: Database.ConflictResolution
    let tableName: String
    let updatedColumns: [String]
    let conditionColumns: [String]
}

extension UpdateQuery {
    private static let cacheLock: ReadWriteLock<[UpdateQuery: String]> = ReadWriteLock([:])
    var sql: String {
        if let sql = Self.cacheLock.read({ $0[self] }) {
            return sql
        }
        
        return Self.cacheLock.withLock { cache in
            let updateSQL = updatedColumns.map { "\($0.quotedDatabaseIdentifier)=?" }.joined(separator: ", ")
            let whereSQL = conditionColumns.map { "\($0.quotedDatabaseIdentifier)=?" }.joined(separator: " AND ")
            let sql: String
            switch onConflict {
            case .abort:
                sql = """
                    UPDATE \(tableName.quotedDatabaseIdentifier) \
                    SET \(updateSQL) \
                    WHERE \(whereSQL)
                    """
            default:
                sql = """
                    UPDATE OR \(onConflict.rawValue) \(tableName.quotedDatabaseIdentifier) \
                    SET \(updateSQL) \
                    WHERE \(whereSQL)
                    """
            }
            
            cache[self] = sql
            return sql
        }
    }
}



private struct DeleteQuery {
    let tableName: String
    let conditionColumns: [String]
}

extension DeleteQuery {
    var sql: String {
        let whereSQL = conditionColumns.map { "\($0.quotedDatabaseIdentifier)=?" }.joined(separator: " AND ")
        return "DELETE FROM \(tableName.quotedDatabaseIdentifier) WHERE \(whereSQL)"
    }
}



private struct ExistsQuery {
    let tableName: String
    let conditionColumns: [String]
}

extension ExistsQuery {
    var sql: String {
        let whereSQL = conditionColumns.map { "\($0.quotedDatabaseIdentifier)=?" }.joined(separator: " AND ")
        return "SELECT EXISTS (SELECT 1 FROM \(tableName.quotedDatabaseIdentifier) WHERE \(whereSQL))"
    }
}
