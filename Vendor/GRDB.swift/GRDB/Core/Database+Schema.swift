
#if GRDBCIPHER 
import SQLCipher
#elseif GRDBFRAMEWORK 
import SQLite3
#elseif GRDBCUSTOMSQLITE 
#elseif SQLCipher
import SQLCipher
#else 
import GRDBSQLite
#endif

extension Database {
    
    struct SchemaCache {
        
        
        var schemaIDs: [DatabaseSchemaID]?
        
        
        fileprivate var schemas: [DatabaseSchemaID: DatabaseSchemaCache] = [:]
        
        
        subscript(schemaID: DatabaseSchemaID) -> DatabaseSchemaCache { 
            get {
                schemas[schemaID] ?? DatabaseSchemaCache()
            }
            set {
                schemas[schemaID] = newValue
            }
        }
        
        mutating func clear() {
            schemaIDs = nil
            schemas.removeAll()
        }
    }
    
    
    
    
    public func withSchemaSource<T>(
        _ schemaSource: (any DatabaseSchemaSource)?,
        execute block: () throws -> T
    ) rethrows -> T {
        SchedulingWatchdog.preconditionValidQueue(self)
        
        let previousSchemaSource = self.schemaSource
        self.schemaSource = schemaSource
        defer {
            self.schemaSource = previousSchemaSource
            clearSchemaCache() 
        }
        
        clearSchemaCache() 
        return try block()
    }
    
    
    
    
    
    
    
    
    
    
    
    
    public func schemaVersion() throws -> Int32 {
        try Int32.fetchOne(internalCachedStatement(sql: "PRAGMA schema_version"))!
    }
    
    
    
    
    
    
    public func clearSchemaCache() {
        
        
        
        SchedulingWatchdog.preconditionValidQueue(self)
        schemaCache.clear()
        
        
        
        
        
        internalStatementCache.clear()
        publicStatementCache.clear()
    }
    
    
    
    func clearSchemaCacheIfNeeded() throws {
        
        
        
        
        let schemaVersion = try self.schemaVersion()
        if lastSchemaVersion != schemaVersion {
            lastSchemaVersion = schemaVersion
            clearSchemaCache()
        }
    }
    
    
    
    
    func fetchSchemaIdentifiers() throws -> [DatabaseSchemaID] {
        if let schemaIDs = schemaCache.schemaIDs {
            return schemaIDs
        }
        
        var schemaIDs = try Array(Row
            .fetchCursor(self, sql: "PRAGMA database_list")
            .map { row -> DatabaseSchemaID in
                DatabaseSchemaID(name: row[1] as String)
            })
        
        
        if let tempIdx = schemaIDs.firstIndex(of: .temp) {
            schemaIDs.swapAt(tempIdx, 0)
        }
        
        schemaCache.schemaIDs = schemaIDs
        return schemaIDs
    }
    
    
    
    
    
    private func schemaIdentifier(named schemaName: String) throws -> DatabaseSchemaID {
        let schemaIDs = try fetchSchemaIdentifiers()
        if let schemaID = schemaIDs.first(where: { $0.name.lowercased() == schemaName.lowercased() }) {
            return schemaID
        } else {
            throw DatabaseError.noSuchSchema(schemaName)
        }
    }
    
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
    
    func table(_ tableName: String) throws -> TableInfo? {
        for schemaID in try fetchSchemaIdentifiers() {
            if let result = try table(for: DatabaseObjectID(name: tableName, schemaID: schemaID)) {
                return result
            }
        }
        return nil
    }
    
    
    func table(for table: DatabaseObjectID) throws -> TableInfo? {
        
        GRDBPrecondition(sqlite3_libversion_number() >= 3037000, "SQLite 3.37+ required")
        return try _table(for: table)
    }
#else
    
    @available(iOS 15.4, macOS 12.4, tvOS 15.4, watchOS 8.5, *) 
    func table(_ tableName: String) throws -> TableInfo? {
        for schemaID in try fetchSchemaIdentifiers() {
            if let result = try table(for: DatabaseObjectID(name: tableName, schemaID: schemaID)) {
                return result
            }
        }
        return nil
    }
    
    
    @available(iOS 15.4, macOS 12.4, tvOS 15.4, watchOS 8.5, *) 
    func table(for table: DatabaseObjectID) throws -> TableInfo? {
        try _table(for: table)
    }
#endif
    
    private func _table(for table: DatabaseObjectID) throws -> TableInfo? {
        assert(sqlite3_libversion_number() >= 3037000, "SQLite 3.37+ required")
        SchedulingWatchdog.preconditionValidQueue(self)
        
        if let tableInfo = schemaCache[table.schemaID].table(table.name) {
            return tableInfo.value
        }
        
        guard let tableInfo = try TableInfo
            .fetchOne(self, sql: "PRAGMA \(table.schemaID.name).table_list(\(table.name.quotedDatabaseIdentifier))")
        else {
            
            schemaCache[table.schemaID].set(tableInfo: .missing, forTable: table.name)
            return nil
        }
        
        schemaCache[table.schemaID].set(tableInfo: .value(tableInfo), forTable: table.name)
        return tableInfo
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func tableExists(_ name: String, in schemaName: String? = nil) throws -> Bool {
        if let schemaName {
            return try exists(type: .table, name: name, in: schemaName)
        }
        
        return try fetchSchemaIdentifiers().contains {
            try exists(type: .table, name: name, in: $0)
        }
    }
    
    private func tableExists(_ table: DatabaseObjectID) throws -> Bool {
        try exists(type: .table, name: table.name, in: table.schemaID)
    }
    
    
    
    
    
    
    public static func isSQLiteInternalTable(_ tableName: String) -> Bool {
        
        
        
        
        
        
        tableName.starts(with: "sqlite_") || tableName.starts(with: "pragma_")
    }
    
    
    
    
    public static func isGRDBInternalTable(_ tableName: String) -> Bool {
        tableName.starts(with: "grdb_")
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func viewExists(_ name: String, in schemaName: String? = nil) throws -> Bool {
        if let schemaName {
            return try exists(type: .view, name: name, in: schemaName)
        }
        
        return try fetchSchemaIdentifiers().contains {
            try exists(type: .view, name: name, in: $0)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func triggerExists(_ name: String, in schemaName: String? = nil) throws -> Bool {
        if let schemaName {
            return try exists(type: .trigger, name: name, in: schemaName)
        }
        
        return try fetchSchemaIdentifiers().contains {
            try exists(type: .trigger, name: name, in: $0)
        }
    }
    
    
    
    
    
    
    
    
    
    
    private func exists(type: SchemaObjectType, name: String, in schemaName: String) throws -> Bool {
        let schemaIDs = try fetchSchemaIdentifiers()
        if let schemaID = schemaIDs.first(where: { $0.name.lowercased() == schemaName.lowercased() }) {
            return try exists(type: type, name: name, in: schemaID)
        } else {
            throw DatabaseError.noSuchSchema(schemaName)
        }
    }
    
    private func exists(type: SchemaObjectType, name: String, in schemaID: DatabaseSchemaID) throws -> Bool {
        
        
        try schema(schemaID).containsObjectNamed(name, ofType: type)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func primaryKey(_ tableName: String, in schemaName: String? = nil) throws -> PrimaryKeyInfo {
        if let schemaName {
            return try introspect(tableNamed: tableName, inSchemaNamed: schemaName, using: primaryKey(_:))
        }
        
        for schemaID in try fetchSchemaIdentifiers() {
            if let result = try primaryKey(DatabaseObjectID(name: tableName, schemaID: schemaID)) {
                return result
            }
        }
        
        if (try? viewExists(tableName, in: schemaName)) == true {
            throw DatabaseError(message: """
                database view \(tableName) has no primary key
                """)
        } else {
            throw DatabaseError.noSuchTable(tableName)
        }
    }
    
    
    
    
    
    
    func filteringPrimaryKeyColumn(_ tableName: String) throws -> String {
        do {
            let primaryKey = try primaryKey(tableName)
            GRDBPrecondition(
                primaryKey.columns.count == 1,
                "Filtering by primary key requires a single-column primary key in the table '\(tableName)'")
            return primaryKey.columns[0]
        } catch let error as DatabaseError {
            
            
            
            
            
            if case .SQLITE_ERROR = error.resultCode,
               (try? viewExists(tableName)) == true
            {
                throw DatabaseError(message: """
                    database view \(tableName) has no primary key
                    """)
            } else {
                throw error
            }
        }
    }
    
    
    private func primaryKey(_ table: DatabaseObjectID) throws -> PrimaryKeyInfo? {
        SchedulingWatchdog.preconditionValidQueue(self)
        
        if let primaryKey = schemaCache[table.schemaID].primaryKey(table.name) {
            return primaryKey.value
        }
        
        var primaryKey: PrimaryKeyInfo?
        
        if let schemaSource,
           try viewExists(table.name, in: table.schemaID.name),
           let primaryKeyColumns = try schemaSource.columnsForPrimaryKey(self, inView: table)
        {
            primaryKey = try fetchPrimitivePrimaryKey(forView: table, columns: primaryKeyColumns)
        }
        
        if primaryKey == nil {
            primaryKey = try fetchPrimitivePrimaryKey(forTable: table)
        }
        
        if let primaryKey {
            schemaCache[table.schemaID].set(primaryKey: .value(primaryKey), forTable: table.name)
            return primaryKey
        } else {
            schemaCache[table.schemaID].set(primaryKey: .missing, forTable: table.name)
            return nil
        }
    }
    
    
    
    
    
    
    func fetchPrimitivePrimaryKey(forTable table: DatabaseObjectID) throws -> PrimaryKeyInfo? {
        SchedulingWatchdog.preconditionValidQueue(self)
        
        if try !tableExists(table) {
            
            return nil
        }
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        guard let columns = try self.columns(in: table) else {
            
            return nil
        }
        
        let pkColumns = columns
            .filter { $0.primaryKeyIndex > 0 }
            .sorted { $0.primaryKeyIndex < $1.primaryKeyIndex }
        
        switch pkColumns.count {
        case 0:
            
            return .hiddenRowID
            
        case 1:
            
            let pkColumn = pkColumns[0]
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            let tableHasRowID = try fetchTableHasRowID(table)
            if pkColumn.type.uppercased() == "INTEGER" && tableHasRowID {
                return .rowID(pkColumn)
            } else {
                return .regular([pkColumn], tableHasRowID: tableHasRowID)
            }
            
        default:
            
            return try .regular(pkColumns, tableHasRowID: fetchTableHasRowID(table))
        }
    }
    
    
    
    
    
    
    
    
    func fetchPrimitivePrimaryKey(
        forView view: DatabaseObjectID,
        columns: [String]
    ) throws -> PrimaryKeyInfo? {
        if columns.isEmpty {
            return nil
        }
        
        guard let infos = try fetchPrimitiveColumns(in: view) else {
            
            return nil
        }
        
        let pkInfos = columns.enumerated().map { index, column in
            guard var info = infos.first(where: { $0.name.lowercased() == column.lowercased() }) else {
                
                
                
                fatalError("""
                    No such column in \(view.schemaID.viewNameInErrorMessages(view.name)): \(column)
                    """)
            }
            
            
            
            info.primaryKeyIndex = index + 1
            
            return info
        }
        
        return .regular(pkInfos, tableHasRowID: false )
    }
    
    
    func columnIsRowID(_ column: String, of tableName: String) throws -> Bool {
        let pk = try primaryKey(tableName)
        return pk.rowIDColumn == column || (pk.tableHasRowID && column.uppercased() == "ROWID")
    }
    
    
    
    
    private func fetchTableHasRowID(_ table: DatabaseObjectID) throws -> Bool {
        
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
        
        if sqlite3_libversion_number() >= 3037000 {
            return try self.table(for: table)!.isWithoutRowIDTable == false
        }
#else
        if #available(iOS 15.4, macOS 12.4, tvOS 15.4, watchOS 8.5, *) { 
            return try self.table(for: table)!.isWithoutRowIDTable == false
        }
#endif
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        let sql = "SELECT rowid AS checkWithoutRowidOptimization FROM \(table.quotedDatabaseIdentifier)"
        var statement: SQLiteStatement?
        let code = sqlite3_prepare_v2(sqliteConnection, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        return code == SQLITE_OK
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func indexes(on tableName: String, in schemaName: String? = nil) throws -> [IndexInfo] {
        if let schemaName {
            return try introspect(tableNamed: tableName, inSchemaNamed: schemaName, using: indexes(on:))
        }
        
        for schemaID in try fetchSchemaIdentifiers() {
            if let result = try indexes(on: DatabaseObjectID(name: tableName, schemaID: schemaID)) {
                return result
            }
        }
        throw DatabaseError.noSuchTable(tableName)
    }
    
    
    private func indexes(on table: DatabaseObjectID) throws -> [IndexInfo]? {
        if let indexes = schemaCache[table.schemaID].indexes(on: table.name) {
            return indexes.value
        }
        
        let indexes = try Row
            
            .fetchAll(self, sql: "PRAGMA \(table.schemaID.name).index_list(\(table.name.quotedDatabaseIdentifier))")
            .compactMap { row -> IndexInfo? in
                let indexName: String = row[1]
                let unique: Bool = row[2]
                let origin: IndexInfo.Origin = row[3]
                
                let indexInfoRows = try Row
                    
                    .fetchAll(self, sql: """
                        PRAGMA \(table.schemaID.name).index_info(\(indexName.quotedDatabaseIdentifier))
                        """)
                    
                    .sorted(by: { ($0[0] as Int) < ($1[0] as Int) })
                var columns: [String] = []
                for indexInfoRow in indexInfoRows {
                    guard let column = indexInfoRow[2] as String? else {
                        
                        
                        
                        
                        
                        
                        return nil
                    }
                    columns.append(column)
                }
                return IndexInfo(name: indexName, columns: columns, isUnique: unique, origin: origin)
            }
        
        if indexes.isEmpty {
            
            
            if try tableExists(table) == false {
                schemaCache[table.schemaID].set(indexes: .missing, forTable: table.name)
                return nil
            }
        }
        
        schemaCache[table.schemaID].set(indexes: .value(indexes), forTable: table.name)
        return indexes
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func table(
        _ tableName: String,
        hasUniqueKey columns: some Collection<String>
    ) throws -> Bool {
        try columnsForUniqueKey(columns, in: tableName) != nil
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func foreignKeys(on tableName: String, in schemaName: String? = nil) throws -> [ForeignKeyInfo] {
        if let schemaName {
            return try introspect(tableNamed: tableName, inSchemaNamed: schemaName, using: foreignKeys(on:))
        }
        
        for schemaID in try fetchSchemaIdentifiers() {
            if let result = try foreignKeys(on: DatabaseObjectID(name: tableName, schemaID: schemaID)) {
                return result
            }
        }
        throw DatabaseError.noSuchTable(tableName)
    }
    
    
    private func foreignKeys(on table: DatabaseObjectID) throws -> [ForeignKeyInfo]? {
        if let foreignKeys = schemaCache[table.schemaID].foreignKeys(on: table.name) {
            return foreignKeys.value
        }
        
        var rawForeignKeys: [(
            id: Int,
            destinationTable: String,
            mapping: [(origin: String, destination: String?, seq: Int)])] = []
        var previousId: Int?
        for row in try Row.fetchAll(self, sql: """
            PRAGMA \(table.schemaID.name).foreign_key_list(\(table.name.quotedDatabaseIdentifier))
            """)
        {
            
            let id: Int = row[0]
            let seq: Int = row[1]
            let table: String = row[2]
            let origin: String = row[3]
            let destination: String? = row[4]
            
            if previousId == id {
                rawForeignKeys[rawForeignKeys.count - 1]
                    .mapping
                    .append((origin: origin, destination: destination, seq: seq))
            } else {
                let mapping = [(origin: origin, destination: destination, seq: seq)]
                rawForeignKeys.append((id: id, destinationTable: table, mapping: mapping))
                previousId = id
            }
        }
        
        if rawForeignKeys.isEmpty {
            
            
            if try tableExists(table) == false {
                schemaCache[table.schemaID].set(foreignKeys: .missing, forTable: table.name)
                return nil
            }
        }
        
        let foreignKeys = try rawForeignKeys.map { (id, destinationTable, columnMapping) -> ForeignKeyInfo in
            let orderedMapping = columnMapping
                .sorted { $0.seq < $1.seq }
                .map { (origin: $0.origin, destination: $0 .destination) }
            
            let completeMapping: [(origin: String, destination: String)]
            if orderedMapping.contains(where: { (_, destination) in destination == nil }) {
                let pk = try primaryKey(destinationTable)
                completeMapping = zip(pk.columns, orderedMapping).map { (pkColumn, arrow) in
                    (origin: arrow.origin, destination: pkColumn)
                }
            } else {
                completeMapping = orderedMapping.map { (origin, destination) in
                    (origin: origin, destination: destination!)
                }
            }
            return ForeignKeyInfo(id: id, destinationTable: destinationTable, mapping: completeMapping)
        }
        
        schemaCache[table.schemaID].set(foreignKeys: .value(foreignKeys), forTable: table.name)
        return foreignKeys
    }
    
    
    public func foreignKeyViolations() throws -> RecordCursor<ForeignKeyViolation> {
        try ForeignKeyViolation.fetchCursor(self, sql: "PRAGMA foreign_key_check")
    }
    
    
    
    
    
    
    
    
    
    
    public func foreignKeyViolations(
        in tableName: String,
        in schemaName: String? = nil)
    throws -> RecordCursor<ForeignKeyViolation>
    {
        if let schemaName {
            let schemaID = try schemaIdentifier(named: schemaName)
            if try exists(type: .table, name: tableName, in: schemaID) {
                return try foreignKeyViolations(in: DatabaseObjectID(name: tableName, schemaID: schemaID))
            } else {
                throw DatabaseError.noSuchTable(tableName)
            }
        }
        
        for schemaID in try fetchSchemaIdentifiers() {
            if try exists(type: .table, name: tableName, in: schemaID) {
                return try foreignKeyViolations(in: DatabaseObjectID(name: tableName, schemaID: schemaID))
            }
        }
        throw DatabaseError.noSuchTable(tableName)
    }
    
    private func foreignKeyViolations(in table: DatabaseObjectID) throws -> RecordCursor<ForeignKeyViolation> {
        try ForeignKeyViolation.fetchCursor(self, sql: """
            PRAGMA \(table.schemaID.name).foreign_key_check(\(table.name.quotedDatabaseIdentifier))
            """)
    }
    
    
    
    
    
    
    
    
    
    public func checkForeignKeys() throws {
        try checkForeignKeys(from: foreignKeyViolations())
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func checkForeignKeys(in tableName: String, in schemaName: String? = nil) throws {
        try checkForeignKeys(from: foreignKeyViolations(in: tableName, in: schemaName))
    }
    
    private func checkForeignKeys(from violations: RecordCursor<ForeignKeyViolation>) throws {
        if let violation = try violations.next() {
            throw violation.databaseError(self)
        }
    }
    
    
    
    
    
    
    
    func canonicalTableName(_ tableName: String) throws -> String? {
        for schemaID in try fetchSchemaIdentifiers() {
            
            if let result = try schema(schemaID).canonicalName(tableName, ofType: .table) {
                return result
            }
            
            
            let schemaTableName = schemaID.unqualifiedSchemaTableName
            if tableName.lowercased() == schemaTableName.lowercased() {
                return schemaTableName
            }
        }
        return nil
    }
    
    func schema(_ schemaID: DatabaseSchemaID) throws -> SchemaInfo {
        if let schemaInfo = schemaCache[schemaID].schemaInfo {
            return schemaInfo
        }
        let schemaInfo = try SchemaInfo(self, schemaTableName: schemaID.schemaTableName)
        schemaCache[schemaID].schemaInfo = schemaInfo
        return schemaInfo
    }
    
    
    
    
    
    
    
    
    
    
    private func introspect<T>(
        tableNamed tableName: String,
        inSchemaNamed schemaName: String,
        using introspector: (DatabaseObjectID) throws -> T?
    ) throws -> T {
        let schemaID = try schemaIdentifier(named: schemaName)
        let table = DatabaseObjectID(name: tableName, schemaID: schemaID)
        
        if let result = try introspector(table) {
            return result
        } else {
            throw DatabaseError.noSuchTable(tableName)
        }
    }
}

extension Database {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func columns(in tableName: String, in schemaName: String? = nil) throws -> [ColumnInfo] {
        if let schemaName {
            return try introspect(tableNamed: tableName, inSchemaNamed: schemaName, using: columns(in:))
        }
        
        for schemaID in try fetchSchemaIdentifiers() {
            if let result = try columns(in: DatabaseObjectID(name: tableName, schemaID: schemaID)) {
                return result
            }
        }
        throw DatabaseError.noSuchTable(tableName)
    }
    
    
    private func columns(in table: DatabaseObjectID) throws -> [ColumnInfo]? {
        if let columns = schemaCache[table.schemaID].columns(in: table.name) {
            return columns.value
        }
        
        if var columns = try fetchPrimitiveColumns(in: table) {
            
            
            columns = columns.filter {
                
                $0.hidden != 1
            }
            schemaCache[table.schemaID].set(columns: .value(columns), forTable: table.name)
            return columns
        } else {
            
            schemaCache[table.schemaID].set(columns: .missing, forTable: table.name)
            return nil
        }
    }
    
    
    
    
    
    
    
    
    func fetchPrimitiveColumns(in table: DatabaseObjectID) throws -> [ColumnInfo]? {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        let columnInfoQuery: String
        if sqlite3_libversion_number() < 3026000 {
            columnInfoQuery = "PRAGMA \(table.schemaID.name).table_info(\(table.name.quotedDatabaseIdentifier))"
        } else {
            
            columnInfoQuery = "PRAGMA \(table.schemaID.name).table_xinfo(\(table.name.quotedDatabaseIdentifier))"
        }
        let columns = try ColumnInfo
            .fetchAll(self, sql: columnInfoQuery)
            .sorted(by: { $0.cid < $1.cid })
        
        if columns.isEmpty {
            
            return nil
        }
        
        return columns
    }
    
    
    
    
    
    
    
    
    func columnsForUniqueKey(
        _ columns: some Collection<String>,
        in tableName: String
    ) throws -> [String]? {
        let lowercasedColumns = Set(columns.map { $0.lowercased() })
        if lowercasedColumns.isEmpty {
            
            return nil
        }
        
        
        if let primaryKey = try? self.primaryKey(tableName) {
            if primaryKey.tableHasRowID && lowercasedColumns == ["rowid"] {
                return ["rowid"]
            }
            
            
            if Set(primaryKey.columns.map { $0.lowercased() }).isSubset(of: lowercasedColumns) {
                return primaryKey.columns
            }
        }
        
        
        if try tableExists(tableName) {
            let matchingIndex = try indexes(on: tableName).first { index in
                index.isUnique && Set(index.columns.map { $0.lowercased() }).isSubset(of: lowercasedColumns)
            }
            if let matchingIndex {
                return matchingIndex.columns
            }
        }
        
        
        return nil
    }
    
    
    
    
    func existenceCheckColumns(in tableName: String) throws -> [String] {
        do {
            
            let primaryKey = try self.primaryKey(tableName)
            if let rowIDColumn = primaryKey.rowIDColumn {
                
                
                
                
                return [rowIDColumn]
            } else if primaryKey.tableHasRowID {
                
                
                
                
                return [Column.rowID.name]
            } else {
                
                
                
                
                return primaryKey.columns
            }
        } catch let error as DatabaseError {
            if case .SQLITE_ERROR = error.resultCode,
               (try? viewExists(tableName)) == true
            {
                
                return try columns(in: tableName).map(\.name)
            } else {
                throw error
            }
        }
    }
}




public struct DatabaseSchemaID: Hashable, Sendable {
    private enum Impl: Hashable {
        
        case main
        
        
        case temp
        
        
        case attached(String)
    }
    
    private var impl: Impl
    
    private init(impl: Impl) {
        self.impl = impl
    }
    
    init(name: String) {
        switch name {
        case "main": self = .main
        case "temp": self = .temp
        case let other: self = .attached(other)
        }
    }
    
    
    public static let main = DatabaseSchemaID(impl: .main)
    
    
    public static let temp = DatabaseSchemaID(impl: .temp)
    
    
    public static func attached(_ name: String) -> DatabaseSchemaID {
        DatabaseSchemaID(impl: .attached(name))
    }
    
    
    
    
    
    
    
    public var name: String {
        switch impl {
        case .main: return "main"
        case .temp: return "temp"
        case let .attached(name): return name
        }
    }
    
    
    
    
    public var schemaTableName: String {
        switch impl {
        case .main: return "sqlite_master"
        case .temp: return "sqlite_temp_master"
        case let .attached(name): return "\(name).sqlite_master"
        }
    }
    
    
    var unqualifiedSchemaTableName: String {
        switch impl {
        case .main, .attached: return "sqlite_master"
        case .temp: return "sqlite_temp_master"
        }
    }
    
    func viewNameInErrorMessages(_ viewName: String) -> String {
        switch impl {
        case .main:
            return "view \(viewName)"
        case .temp:
            return "temporary view \(viewName)"
        case .attached(let schemaName):
            return "view \(schemaName).\(viewName)"
        }
    }
}


public struct DatabaseObjectID: Hashable, Sendable {
    
    public var name: String
    
    
    public var schemaID: DatabaseSchemaID
    
    public init(name: String, schemaID: DatabaseSchemaID) {
        self.name = name
        self.schemaID = schemaID
    }
    
    
    
    
    
    
    
    
    
    
    
    
    var quotedDatabaseIdentifier: String {
        "\(schemaID.name).\(name.quotedDatabaseIdentifier)"
    }
}










public struct ColumnInfo: FetchableRecord, Sendable {
    let cid: Int
    let hidden: Int?
    
    
    public let name: String
    
    
    
    
    
    
    
    public let type: String
    
    
    
    
    
    var columnType: Database.ColumnType? {
        if type.isEmpty {
            return nil
        } else {
            return Database.ColumnType(rawValue: type)
        }
    }
    
    
    public let isNotNull: Bool
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public let defaultValueSQL: String?
    
    
    
    
    public fileprivate(set) var primaryKeyIndex: Int
    
    public init(row: Row) {
        cid = row["cid"]
        name = row["name"]
        type = row["type"]
        isNotNull = row["notnull"]
        defaultValueSQL = row["dflt_value"]
        primaryKeyIndex = row["pk"]
        hidden = row["hidden"]
    }
}










public struct IndexInfo: Sendable{
    
    public struct Origin: RawRepresentable, Equatable, DatabaseValueConvertible, Sendable {
        public var rawValue: String
        
        public init(rawValue: String) {
            self.rawValue = rawValue
        }
        
        
        public static let createIndex = Origin(rawValue: "c")
        
        
        public static let uniqueConstraint = Origin(rawValue: "u")
        
        
        public static let primaryKeyConstraint = Origin(rawValue: "pk")
    }
    
    
    public let name: String
    
    
    public let columns: [String]
    
    
    public let isUnique: Bool
    
    
    public let origin: Origin
}












































public struct ForeignKeyViolation: Sendable {
    
    public var originTable: String
    
    
    
    
    public var originRowID: Int64?
    
    
    public var destinationTable: String
    
    
    
    
    
    public var foreignKeyId: Int
    
    
    
    
    
    
    
    
    
    
    
    public func failureDescription(_ db: Database) throws -> String {
        
        let originRow = try originRowID.flatMap { rowid in
            try Row.fetchOne(db, sql: "SELECT * FROM \(originTable.quotedDatabaseIdentifier) WHERE rowid = \(rowid)")
        }
        let foreignKey = try db.foreignKeys(on: originTable).first(where: { foreignKey in
            foreignKey.id == foreignKeyId
        })
        
        var description: String
        if let foreignKey {
            description = """
                FOREIGN KEY constraint violation - \
                from \(originTable)(\(foreignKey.originColumns.joined(separator: ", "))) \
                to \(destinationTable)(\(foreignKey.destinationColumns.joined(separator: ", ")))
                """
        } else {
            description = "FOREIGN KEY constraint violation - from \(originTable) to \(destinationTable)"
        }
        
        if let originRow {
            description += ", in \(String(describing: originRow))"
        } else if let originRowID {
            description += ", in rowid \(originRowID)"
        }
        
        return description
    }
    
    
    
    
    public func databaseError(_ db: Database) -> DatabaseError {
        
        
        let message = (try? failureDescription(db)) ?? String(describing: self)
        return DatabaseError(
            resultCode: .SQLITE_CONSTRAINT_FOREIGNKEY,
            message: message)
    }
}

extension ForeignKeyViolation: FetchableRecord {
    public init(row: Row) {
        originTable = row[0]
        originRowID = row[1]
        destinationTable = row[2]
        foreignKeyId = row[3]
    }
}

extension ForeignKeyViolation: CustomStringConvertible {
    
    
    
    
    
    
    
    
    
    public var description: String {
        if let originRowID {
            return """
                FOREIGN KEY constraint violation - from \(originTable) to \(destinationTable), \
                in rowid \(originRowID)
                """
        } else {
            return """
                FOREIGN KEY constraint violation - from \(originTable) to \(destinationTable)
                """
        }
    }
}



























































public struct PrimaryKeyInfo: Sendable {
    private enum Impl {
        
        case hiddenRowID
        
        
        
        case rowID(ColumnInfo)
        
        
        
        case regular(columnInfos: [ColumnInfo], tableHasRowID: Bool)
    }
    
    private let impl: Impl
    
    static func rowID(_ columnInfo: ColumnInfo) -> PrimaryKeyInfo {
        PrimaryKeyInfo(impl: .rowID(columnInfo))
    }
    
    static func regular(_ columnInfos: [ColumnInfo], tableHasRowID: Bool) -> PrimaryKeyInfo {
        assert(!columnInfos.isEmpty)
        return PrimaryKeyInfo(impl: .regular(columnInfos: columnInfos, tableHasRowID: tableHasRowID))
    }
    
    static let hiddenRowID = PrimaryKeyInfo(impl: .hiddenRowID)
    
    
    public var columns: [String] {
        switch impl {
        case .hiddenRowID:
            return [Column.rowID.name]
        case let .rowID(columnInfo):
            return [columnInfo.name]
        case let .regular(columnInfos: columnInfos, tableHasRowID: _):
            return columnInfos.map(\.name)
        }
    }
    
    
    
    var columnInfos: [ColumnInfo]? {
        switch impl {
        case .hiddenRowID:
            return nil
        case let .rowID(columnInfo):
            return [columnInfo]
        case let .regular(columnInfos: columnInfos, tableHasRowID: _):
            return columnInfos
        }
    }
    
    
    
    
    
    public var rowIDColumn: String? {
        switch impl {
        case .hiddenRowID:
            return nil
        case .rowID(let columnInfo):
            return columnInfo.name
        case .regular:
            return nil
        }
    }
    
    
    public var isRowID: Bool {
        switch impl {
        case .hiddenRowID:
            return true
        case .rowID:
            return true
        case .regular:
            return false
        }
    }
    
    
    
    
    var tableHasRowID: Bool {
        switch impl {
        case .hiddenRowID:
            return true
        case .rowID:
            return true
        case let .regular(columnInfos: _, tableHasRowID: tableHasRowID):
            return tableHasRowID
        }
    }
    
    
    
    
    var fastPrimaryKeyColumn: String? {
        if let rowIDColumn {
            
            
            
            
            return rowIDColumn
        } else if tableHasRowID {
            
            
            
            
            return Column.rowID.name
        } else if columns.count == 1 {
            
            
            
            
            
            return columns[0]
        } else {
            
            
            return nil
        }
    }
}







public struct ForeignKeyInfo: Sendable {
    
    public var id: Int
    
    
    public let destinationTable: String
    
    
    public let mapping: [(origin: String, destination: String)]
    
    
    public var originColumns: [String] {
        mapping.map(\.origin)
    }
    
    
    public var destinationColumns: [String] {
        mapping.map(\.destination)
    }
}


struct TableInfo: FetchableRecord {
    struct Kind: RawRepresentable {
        var rawValue: String
        
        static let table = Kind(rawValue: "table")
        static let view = Kind(rawValue: "view")
        static let shadow = Kind(rawValue: "shadow")
        static let virtual = Kind(rawValue: "virtual")
    }
    
    var schemaID: DatabaseSchemaID
    var name: String
    var kind: Kind
    var columnCount: Int
    
    var isWithoutRowIDTable: Bool
    var strict: Bool
    
    init(row: Row) throws {
        schemaID = DatabaseSchemaID(name: row[0] as String)
        name = row[1]
        kind = Kind(rawValue: row[2])
        columnCount = row[3]
        isWithoutRowIDTable = row[4]
        strict = row[5]
    }
}


struct SchemaObjectType: Hashable, RawRepresentable, DatabaseValueConvertible {
    var rawValue: String
    static let index = SchemaObjectType(rawValue: "index")
    static let table = SchemaObjectType(rawValue: "table")
    static let trigger = SchemaObjectType(rawValue: "trigger")
    static let view = SchemaObjectType(rawValue: "view")
}


struct SchemaObject: Hashable, FetchableRecord {
    var type: SchemaObjectType
    var name: String
    var tbl_name: String?
    var sql: String?
    
    init(row: Row) throws {
        
        type = row["type"]
        name = row["name"]
        tbl_name = row["tbl_name"]
        sql = row["sql"]
    }
}


struct SchemaInfo: Equatable {
    let objects: Set<SchemaObject>
    
    
    
    func containsObjectNamed(_ name: String, ofType type: SchemaObjectType) -> Bool {
        let name = name.lowercased()
        return objects.contains {
            $0.type == type && $0.name.lowercased() == name
        }
    }
    
    
    
    
    
    func canonicalName(_ name: String, ofType type: SchemaObjectType) -> String? {
        let name = name.lowercased()
        return objects
            .first { $0.type == type && $0.name.lowercased() == name }?
            .name
    }
    
    func filter(_ isIncluded: (SchemaObject) -> Bool) -> Self {
        SchemaInfo(objects: objects.filter(isIncluded))
    }
}

extension SchemaInfo {
    
    init(_ db: Database, schemaTableName: String) throws {
        objects = try SchemaObject.fetchSet(db, sql: """
            SELECT type, name, tbl_name, sql FROM \(schemaTableName)
            """)
    }
}
