









































public struct DatabaseRegion: Sendable {
    
    private var tableRegions: [CaseInsensitiveIdentifier: TableRegion]?
    
    private init(tableRegions: [CaseInsensitiveIdentifier: TableRegion]?) {
        self.tableRegions = tableRegions
    }
    
    
    public var isEmpty: Bool {
        guard let tableRegions else {
            
            return false
        }
        return tableRegions.isEmpty
    }
    
    
    public var isFullDatabase: Bool {
        tableRegions == nil
    }
    
    
    public static let fullDatabase = DatabaseRegion(tableRegions: nil)
    
    
    public init() {
        self.init(tableRegions: [:])
    }
    
    
    
    
    init(table: String) {
        let table = CaseInsensitiveIdentifier(rawValue: table)
        self.init(tableRegions: [table: TableRegion(columns: nil, rowIds: nil)])
    }
    
    
    init(table: String, columns: Set<String>) {
        let table = CaseInsensitiveIdentifier(rawValue: table)
        let columns = Set(columns.map(CaseInsensitiveIdentifier.init))
        self.init(tableRegions: [table: TableRegion(columns: columns, rowIds: nil)])
    }
    
    
    init(table: String, rowIds: Set<Int64>) {
        let table = CaseInsensitiveIdentifier(rawValue: table)
        self.init(tableRegions: [table: TableRegion(columns: nil, rowIds: rowIds)])
    }
    
    
    init(table: String, columns: Set<String>, rowIds: Set<Int64>) {
        let table = CaseInsensitiveIdentifier(rawValue: table)
        let columns = Set(columns.map(CaseInsensitiveIdentifier.init))
        self.init(tableRegions: [table: TableRegion(columns: columns, rowIds: rowIds)])
    }
    
    
    
    
    
    
    func intersection(_ other: DatabaseRegion) -> DatabaseRegion {
        guard let tableRegions else { return other }
        guard let otherTableRegions = other.tableRegions else { return self }
        
        var tableRegionsIntersection: [CaseInsensitiveIdentifier: TableRegion] = [:]
        for (table, tableRegion) in tableRegions {
            guard let otherTableRegion = otherTableRegions
                    .first(where: { (otherTable, _) in otherTable == table })?
                    .value else { continue }
            let tableRegionIntersection = tableRegion.intersection(otherTableRegion)
            guard !tableRegionIntersection.isEmpty else { continue }
            tableRegionsIntersection[table] = tableRegionIntersection
        }
        
        return DatabaseRegion(tableRegions: tableRegionsIntersection)
    }
    
    
    func tableIntersection(_ table: String, rowIds: Set<Int64>) -> DatabaseRegion {
        guard var tableRegions else {
            return DatabaseRegion(table: table, rowIds: rowIds)
        }
        
        let table = CaseInsensitiveIdentifier(rawValue: table)
        guard let tableRegion = tableRegions[table] else {
            return self
        }
        
        let intersection = tableRegion.intersection(TableRegion(columns: nil, rowIds: rowIds))
        if intersection.isEmpty {
            tableRegions.removeValue(forKey: table)
        } else {
            tableRegions[table] = intersection
        }
        return DatabaseRegion(tableRegions: tableRegions)
    }
    
    
    public func union(_ other: DatabaseRegion) -> DatabaseRegion {
        guard let tableRegions else { return .fullDatabase }
        guard let otherTableRegions = other.tableRegions else { return .fullDatabase }
        
        var tableRegionsUnion: [CaseInsensitiveIdentifier: TableRegion] = [:]
        let tableNames = Set(tableRegions.keys).union(Set(otherTableRegions.keys))
        for table in tableNames {
            let tableRegion = tableRegions[table]
            let otherTableRegion = otherTableRegions[table]
            let tableRegionUnion: TableRegion
            switch (tableRegion, otherTableRegion) {
            case (nil, nil):
                preconditionFailure()
            case let (nil, tableRegion?), let (tableRegion?, nil):
                tableRegionUnion = tableRegion
            case let (tableRegion?, otherTableRegion?):
                tableRegionUnion = tableRegion.union(otherTableRegion)
            }
            tableRegionsUnion[table] = tableRegionUnion
        }
        
        return DatabaseRegion(tableRegions: tableRegionsUnion)
    }
    
    
    public mutating func formUnion(_ other: DatabaseRegion) {
        self = union(other)
    }
    
    
    mutating func insert(table: String) {
        guard tableRegions != nil else { return }
        let table = CaseInsensitiveIdentifier(rawValue: table)
        tableRegions![table, default: TableRegion()].insertAllRowsAndColumns()
    }
    
    
    mutating func insert(table: String, column: String) {
        assert(!column.isEmpty)
        guard tableRegions != nil else { return }
        let table = CaseInsensitiveIdentifier(rawValue: table)
        let column = CaseInsensitiveIdentifier(rawValue: column)
        tableRegions![table, default: TableRegion(columns: [column])].insertAllRowsAndColumn(column)
    }
    
    
    func observableRegion(_ db: Database) throws -> DatabaseRegion {
        
        
        
        
        
        
        
        
        try ignoringInternalSQLiteTables().canonicalTables(db)
    }
    
    
    
    
    func canonicalTables(_ db: Database) throws -> DatabaseRegion {
        guard let tableRegions else { return .fullDatabase }
        var region = DatabaseRegion()
        for (table, tableRegion) in tableRegions {
            if let canonicalTableName = try db.canonicalTableName(table.rawValue) {
                let table = CaseInsensitiveIdentifier(rawValue: canonicalTableName)
                region.formUnion(DatabaseRegion(tableRegions: [table: tableRegion]))
            }
        }
        return region
    }
    
    
    private func ignoringInternalSQLiteTables() -> DatabaseRegion {
        guard let tableRegions else { return .fullDatabase }
        let filteredRegions = tableRegions.filter {
            !Database.isSQLiteInternalTable($0.key.rawValue)
        }
        return DatabaseRegion(tableRegions: filteredRegions)
    }
}

extension DatabaseRegion {
    
    
    
    
    
    public func isModified(byEventsOfKind eventKind: DatabaseEventKind) -> Bool {
        intersection(eventKind.modifiedRegion).isEmpty == false
    }
    
    
    
    
    
    
    public func isModified(by event: DatabaseEvent) -> Bool {
        guard let tableRegions else {
            
            return true
        }
        
        guard let tableRegion = tableRegions[CaseInsensitiveIdentifier(rawValue: event.tableName)] else {
            
            
            
            
            
            
            
            return true
        }
        return tableRegion.contains(rowID: event.rowID)
    }
    
    
    
    
    func impactfulEventKinds(_ db: Database) throws -> [DatabaseEventKind] {
        if let tableRegions {
            return try tableRegions.flatMap { (table, tableRegion) -> [DatabaseEventKind] in
                let tableName = table.rawValue 
                let columnNames: Set<String>
                if let columns = tableRegion.columns {
                    columnNames = Set(columns.map(\.rawValue))
                } else {
                    columnNames = try Set(db.columns(in: tableName).map(\.name))
                }
                
                return [
                    DatabaseEventKind.delete(tableName: tableName),
                    DatabaseEventKind.insert(tableName: tableName),
                    DatabaseEventKind.update(tableName: tableName, columnNames: columnNames),
                ]
            }
        } else {
            
            return try db.fetchSchemaIdentifiers().flatMap { schemaID in
                let schema = try db.schema(schemaID)
                return try schema.objects
                    .filter { $0.type == .table }
                    .flatMap { table in
                        let columnNames = try Set(db.columns(in: table.name).map(\.name))
                        return [
                            DatabaseEventKind.delete(tableName: table.name),
                            DatabaseEventKind.insert(tableName: table.name),
                            DatabaseEventKind.update(tableName: table.name, columnNames: columnNames),
                        ]
                    }
            }
        }
    }
}

extension DatabaseRegion: Equatable {
    public static func == (lhs: DatabaseRegion, rhs: DatabaseRegion) -> Bool {
        switch (lhs.tableRegions, rhs.tableRegions) {
        case (nil, nil):
            return true
        case let (ltableRegions?, rtableRegions?):
            let ltableNames = Set(ltableRegions.keys)
            let rtableNames = Set(rtableRegions.keys)
            guard ltableNames == rtableNames else {
                return false
            }
            for tableName in ltableNames where ltableRegions[tableName]! != rtableRegions[tableName]! {
                return false
            }
            return true
        default:
            return false
        }
    }
}

extension DatabaseRegion: CustomStringConvertible {
    public var description: String {
        guard let tableRegions else {
            return "full database"
        }
        if tableRegions.isEmpty {
            return "empty"
        }
        return tableRegions
            .sorted(by: { (l, r) in l.key.rawValue < r.key.rawValue })
            .map { (table, tableRegion) in
                var desc = table.rawValue
                if let columns = tableRegion.columns {
                    desc += "(" + columns.map(\.rawValue).sorted().joined(separator: ",") + ")"
                } else {
                    desc += "(*)"
                }
                if let rowIds = tableRegion.rowIds {
                    desc += "[" + rowIds.sorted().map { "\($0)" }.joined(separator: ",") + "]"
                }
                return desc
            }
            .joined(separator: ",")
    }
}

private struct TableRegion: Equatable {
    var columns: Set<CaseInsensitiveIdentifier>? 
    var rowIds: Set<Int64>? 
    
    var isEmpty: Bool {
        if let columns, columns.isEmpty { return true }
        if let rowIds, rowIds.isEmpty { return true }
        return false
    }
    
    func intersection(_ other: TableRegion) -> TableRegion {
        let columnsIntersection: Set<CaseInsensitiveIdentifier>?
        switch (self.columns, other.columns) {
        case let (nil, columns), let (columns, nil):
            columnsIntersection = columns
        case let (columns?, other?):
            columnsIntersection = columns.intersection(other)
        }
        
        let rowIdsIntersection: Set<Int64>?
        switch (self.rowIds, other.rowIds) {
        case let (nil, rowIds), let (rowIds, nil):
            rowIdsIntersection = rowIds
        case let (rowIds?, other?):
            rowIdsIntersection = rowIds.intersection(other)
        }
        
        return TableRegion(columns: columnsIntersection, rowIds: rowIdsIntersection)
    }
    
    func union(_ other: TableRegion) -> TableRegion {
        let columnsUnion: Set<CaseInsensitiveIdentifier>?
        switch (self.columns, other.columns) {
        case (nil, _), (_, nil):
            columnsUnion = nil
        case let (columns?, other?):
            columnsUnion = columns.union(other)
        }
        
        let rowIdsUnion: Set<Int64>?
        switch (self.rowIds, other.rowIds) {
        case (nil, _), (_, nil):
            rowIdsUnion = nil
        case let (rowIds?, other?):
            rowIdsUnion = rowIds.union(other)
        }
        
        return TableRegion(columns: columnsUnion, rowIds: rowIdsUnion)
    }
    
    mutating func insertAllRowsAndColumns() {
        rowIds = nil
        columns = nil
    }
    
    mutating func insertAllRowsAndColumn(_ column: CaseInsensitiveIdentifier) {
        rowIds = nil
        if columns != nil {
            columns!.insert(column)
        }
    }
    
    func contains(rowID: Int64) -> Bool {
        guard let rowIds else {
            return true
        }
        return rowIds.contains(rowID)
    }
}







































public protocol DatabaseRegionConvertible: Sendable {
    
    
    
    func databaseRegion(_ db: Database) throws -> DatabaseRegion
}

extension DatabaseRegionConvertible where Self == DatabaseRegion {
    
    
    public static var fullDatabase: Self { DatabaseRegion.fullDatabase }
}

extension DatabaseRegion: DatabaseRegionConvertible {
    public func databaseRegion(_ db: Database) throws -> DatabaseRegion {
        self
    }
}


public struct AnyDatabaseRegionConvertible: DatabaseRegionConvertible {
    let _region: @Sendable (Database) throws -> DatabaseRegion
    
    public init(_ region: @escaping @Sendable (Database) throws -> DatabaseRegion) {
        _region = region
    }
    
    public init(_ region: some DatabaseRegionConvertible) {
        _region = { try region.databaseRegion($0) }
    }
    
    public func databaseRegion(_ db: Database) throws -> DatabaseRegion {
        try _region(db)
    }
}



extension DatabaseRegion {
    static func union(_ regions: DatabaseRegion...) -> DatabaseRegion {
        regions.reduce(into: DatabaseRegion()) { union, region in
            union.formUnion(region)
        }
    }
    
    static func union(_ regions: [any DatabaseRegionConvertible]) -> @Sendable (Database) throws -> DatabaseRegion {
        return { db in
            try regions.reduce(into: DatabaseRegion()) { union, region in
                try union.formUnion(region.databaseRegion(db))
            }
        }
    }
}
