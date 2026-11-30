
















public struct SQLSelection: Sendable {
    private var impl: Impl
    
    
    private enum Impl {
        
        case allColumns
        
        
        case qualifiedAllColumns(TableAliasBase)
        
        
        case allColumnsExcluding(Set<CaseInsensitiveIdentifier>)
        
        
        case qualifiedAllColumnsExcluding(TableAliasBase, Set<CaseInsensitiveIdentifier>)

        
        case expression(SQLExpression)
        
        
        
        
        case aliasedExpression(SQLExpression, String)
        
        
        case literal(SQL)
    }
    
    
    static let allColumns = SQLSelection(impl: .allColumns)
    
    
    static func allColumnsExcluding(_ excludedColumns: Set<CaseInsensitiveIdentifier>) -> Self {
        SQLSelection(impl: .allColumnsExcluding(excludedColumns))
    }
    
    
    static func qualifiedAllColumns(_ alias: TableAliasBase) -> Self {
        self.init(impl: .qualifiedAllColumns(alias))
    }
    
    
    static func qualifiedAllColumnsExcluding(
        _ alias: TableAliasBase,
        _ excludedColumns: Set<CaseInsensitiveIdentifier>
    ) -> Self {
        self.init(impl: .qualifiedAllColumnsExcluding(alias, excludedColumns))
    }
    
    
    static func expression(_ expression: SQLExpression) -> Self {
        self.init(impl: .expression(expression))
    }
    
    
    
    
    static func aliasedExpression(_ expression: SQLExpression, _ name: String) -> Self {
        self.init(impl: .aliasedExpression(expression, name))
    }
    
    
    static func literal(_ sqlLiteral: SQL) -> Self {
        self.init(impl: .literal(sqlLiteral))
    }
}

extension SQLSelection {
    
    
    
    func columnCount(_ context: SQLGenerationContext) throws -> Int? {
        switch impl {
        case .allColumns, .allColumnsExcluding:
            
            
            return nil
            
        case let .qualifiedAllColumns(alias):
            return try context.columnCount(in: alias.tableName, excluding: [])
            
        case let .qualifiedAllColumnsExcluding(alias, excludedColumns):
            return try context.columnCount(in: alias.tableName, excluding: excludedColumns)
            
        case .expression,
             .aliasedExpression:
            return 1
            
        case .literal:
            
            
            return nil
        }
    }
    
    
    func count(distinct: Bool) -> SQLCount? {
        switch impl {
        case .allColumns:
            
            if distinct {
                
                return nil
            }
            
            
            
            
            return .all
            
        case .allColumnsExcluding:
            
            if distinct {
                
                
                
                
                
                
                
                
                
                
                return nil
            }
            
            
            
            
            return .all
            
        case .qualifiedAllColumns, .qualifiedAllColumnsExcluding:
            return nil
            
        case let .expression(expression),
             let .aliasedExpression(expression, _):
            if distinct {
                
                
                
                return .distinct(expression)
            } else {
                
                
                
                return .all
            }
            
        case .literal:
            return nil
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func sql(_ context: SQLGenerationContext) throws -> String {
        switch impl {
        case .allColumns:
            return "*"
            
        case .allColumnsExcluding:
            
            
            
            fatalError("Not implemented, or invalid query")
            
        case let .qualifiedAllColumns(alias):
            if let qualifier = context.qualifier(for: alias) {
                return qualifier.quotedDatabaseIdentifier + ".*"
            }
            return "*"
        
        case let .qualifiedAllColumnsExcluding(alias, excludedColumns):
            let columnsNames = try context.columnNames(in: alias.tableName)
            let remainingColumnsNames = if excludedColumns.isEmpty {
                columnsNames
            } else {
                columnsNames.filter {
                    !excludedColumns.contains(CaseInsensitiveIdentifier(rawValue: $0))
                }
            }
            if columnsNames.count == remainingColumnsNames.count {
                
                if let qualifier = context.qualifier(for: alias) {
                    return qualifier.quotedDatabaseIdentifier + ".*"
                }
                return "*"
            } else {
                return try remainingColumnsNames
                    .map { try SQLExpression.column($0).qualified(with: alias).sql(context) }
                    .joined(separator: ", ")
            }
            
        case let .expression(expression):
            return try expression.sql(context)
            
        case let .aliasedExpression(expression, name):
            return try expression.sql(context) + " AS " + name.quotedDatabaseIdentifier
            
        case let .literal(sqlLiteral):
            return try sqlLiteral.sql(context)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    var isAggregate: Bool {
        switch impl {
        case let .expression(expression),
             let .aliasedExpression(expression, _):
            return expression.isAggregate
            
        default:
            return false
        }
    }
    
    
    func qualified(with alias: TableAliasBase) -> SQLSelection {
        switch impl {
        case .qualifiedAllColumns, .qualifiedAllColumnsExcluding:
            return self
            
        case .allColumns:
            return .qualifiedAllColumns(alias)
            
        case let .allColumnsExcluding(excludedColumns):
            return .qualifiedAllColumnsExcluding(alias, excludedColumns)
            
        case let .expression(expression):
            return .expression(expression.qualified(with: alias))
            
        case let .aliasedExpression(expression, name):
            return .aliasedExpression(expression.qualified(with: alias), name)
            
        case let .literal(sqlLiteral):
            return .literal(sqlLiteral.qualified(with: alias))
        }
    }
    
    
    
    
    
    
    
    var requiresTrivialCount: Bool {
        switch impl {
        case .aliasedExpression, .literal:
            
            
            
            
            
            return true
        case .allColumns, .qualifiedAllColumns:
            return false
        case .allColumnsExcluding, .qualifiedAllColumnsExcluding:
            return false
        case .expression:
            return false
        }
    }
}

extension [SQLSelection] {
    
    
    
    
    
    func columnCount(_ context: SQLGenerationContext) throws -> Int {
        try reduce(0) { acc, selection in
            guard let count = try selection.columnCount(context) else {
                
                
                
                fatalError("""
                    Selection literals don't known how many columns they contain. \
                    To resolve this error, select one or several expressions instead.
                    """)
            }
            
            return acc + count
        }
    }
}

enum SQLCount {
    
    case all
    
    
    case distinct(SQLExpression)
}





















public protocol SQLSelectable {
    
    var sqlSelection: SQLSelection { get }
}

extension SQLSelectable where Self == Column {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static var rowID: Self { Column.rowID }
}

extension SQLSelection: SQLSelectable {
    
    @available(*, deprecated, message: "Already SQLSelection")
    public var sqlSelection: SQLSelection { self }
}

















public struct AllColumns: Sendable {
    
    public init() { }
}

extension AllColumns: SQLSelectable {
    public var sqlSelection: SQLSelection {
        .allColumns
    }
}

extension SQLSelectable where Self == AllColumns {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static var allColumns: AllColumns { AllColumns() }
}


















public struct AllColumnsExcluding: Sendable {
    var excludedColumns: Set<CaseInsensitiveIdentifier>
    
    public init(_ excludedColumns: some Collection<String>) {
        self.excludedColumns = Set(excludedColumns.lazy.map {
            CaseInsensitiveIdentifier(rawValue: $0)
        })
    }
}

extension AllColumnsExcluding: SQLSelectable {
    public var sqlSelection: SQLSelection {
        .allColumnsExcluding(excludedColumns)
    }
}

extension SQLSelectable where Self == AllColumnsExcluding {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func allColumns(excluding excludedColumns: some Collection<String>) -> Self {
        AllColumnsExcluding(excludedColumns)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func allColumns(excluding excludedColumns: some Collection<any ColumnExpression>) -> Self {
        AllColumnsExcluding(excludedColumns.map(\.name))
    }
}
