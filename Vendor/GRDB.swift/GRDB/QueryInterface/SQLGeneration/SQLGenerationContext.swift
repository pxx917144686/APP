








final class SQLGenerationContext {
    private enum Parent {
        case none(db: Database, argumentsSink: StatementArgumentsSink)
        case context(SQLGenerationContext)
    }
    
    
    var db: Database {
        switch parent {
        case let .none(db: db, argumentsSink: _): return db
        case let .context(context): return context.db
        }
    }
    
    
    var arguments: StatementArguments { argumentsSink.arguments }
    
    
    
    
    private let parent: Parent
    
    
    private var argumentsSink: StatementArgumentsSink {
        switch parent {
        case let .none(db: _, argumentsSink: argumentsSink): return argumentsSink
        case let .context(context): return context.argumentsSink
        }
    }
    
    private let resolvedNames: [TableAliasBase: String]
    private let ownAliases: Set<TableAliasBase>
    private let ownCTEs: [String: SQLCTE]
    
    
    
    
    
    
    
    init(
        _ db: Database,
        argumentsSink: StatementArgumentsSink = StatementArgumentsSink(),
        aliases: [TableAliasBase] = [],
        ctes: OrderedDictionary<String, SQLCTE> = [:])
    {
        self.parent = .none(db: db, argumentsSink: argumentsSink)
        self.resolvedNames = aliases.resolvedNames
        self.ownAliases = Set(aliases)
        self.ownCTEs = Dictionary(uniqueKeysWithValues: ctes.lazy.map { ($0.lowercased(), $1) })
    }
    
    
    
    
    
    
    private init(
        parent: SQLGenerationContext,
        aliases: [TableAliasBase],
        ctes: OrderedDictionary<String, SQLCTE>)
    {
        self.parent = .context(parent)
        self.resolvedNames = aliases.resolvedNames
        self.ownAliases = Set(aliases)
        self.ownCTEs = Dictionary(uniqueKeysWithValues: ctes.lazy.map { ($0.lowercased(), $1) })
    }
    
    
    func subqueryContext(
        aliases: [TableAliasBase] = [],
        ctes: OrderedDictionary<String, SQLCTE> = [:]) -> SQLGenerationContext
    {
        SQLGenerationContext(parent: self, aliases: aliases, ctes: ctes)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func append(arguments: StatementArguments) -> Bool {
        argumentsSink.append(arguments: arguments)
    }
    
    
    
    
    
    
    
    
    func qualifier(for alias: TableAliasBase) -> String? {
        if alias.hasUserName {
            return alias.identityName
        }
        if !ownAliases.contains(alias) {
            return resolvedName(for: alias)
        }
        if ownAliases.count > 1 {
            return resolvedName(for: alias)
        }
        return nil
    }
    
    
    func resolvedName(for alias: TableAliasBase) -> String {
        if let name = resolvedNames[alias] {
            return name
        }
        switch parent {
        case .none:
            return alias.identityName
        case let .context(context):
            return context.resolvedName(for: alias)
        }
    }
    
    
    func aliasName(for alias: TableAliasBase) -> String? {
        let resolvedName = self.resolvedName(for: alias)
        if resolvedName != alias.tableName {
            return resolvedName
        }
        return nil
    }
    
    
    
    
    
    
    func columnCount(
        in tableName: String,
        excluding excludedColumns: Set<CaseInsensitiveIdentifier>
    ) throws -> Int {
        if let cte = ownCTEs[tableName.lowercased()] {
            if excludedColumns.isEmpty {
                return try cte.columnCount(db)
            } else {
                fatalError("Not implemented: counting CTE columns with excluded columns")
            }
        }
        switch parent {
        case let .context(context):
            return try context.columnCount(in: tableName, excluding: excludedColumns)
        case let .none(db: db, argumentsSink: _):
            if excludedColumns.isEmpty {
                return try db.columns(in: tableName).count
            } else {
                return try db
                    .columns(in: tableName)
                    .filter { !excludedColumns.contains(CaseInsensitiveIdentifier(rawValue: $0.name)) }
                    .count
            }
        }
    }
    
    
    
    
    
    func columnNames(in tableName: String) throws -> [String] {
        if ownCTEs[tableName.lowercased()] != nil {
            fatalError("Not implemented: extracing CTE column names")
        }
        switch parent {
        case let .context(context):
            return try context.columnNames(in: tableName)
        case let .none(db: db, argumentsSink: _):
            return try db.columns(in: tableName).map(\.name)
        }
    }
}



class StatementArgumentsSink {
    private(set) var arguments: StatementArguments
    private let rawSQL: Bool
    
    
    
    
    
    
    
    
    nonisolated(unsafe) static let literalValues = StatementArgumentsSink(rawSQL: true)
    
    private init(rawSQL: Bool) {
        self.arguments = []
        self.rawSQL = rawSQL
    }
    
    
    
    
    
    convenience init() {
        self.init(rawSQL: false)
    }
    
    
    
    
    fileprivate func append(arguments: StatementArguments) -> Bool {
        if arguments.isEmpty {
            return true
        }
        if rawSQL {
            return false
        }
        self.arguments += arguments
        return true
    }
}

extension [TableAliasBase] {
    
    fileprivate var resolvedNames: [TableAliasBase: String] {
        
        
        
        
        
        
        
        
        GRDBPrecondition(count == Set(self).count, "A TableAlias most not be used to refer to multiple tables")
        
        let groups = Dictionary(grouping: self) {
            $0.identityName.lowercased()
        }
        
        var uniqueLowercaseNames: Set<String> = []
        var ambiguousGroups: [[TableAliasBase]] = []
        
        for (lowercaseName, group) in groups {
            if group.count > 1 {
                
                GRDBPrecondition(
                    group.countElements(where: \.hasUserName) < 2,
                    "ambiguous alias: \(group[0].identityName)")
                ambiguousGroups.append(group)
            } else {
                uniqueLowercaseNames.insert(lowercaseName)
            }
        }
        
        var resolvedNames: [TableAliasBase: String] = [:]
        for group in ambiguousGroups {
            var index = 1
            for alias in group {
                if alias.hasUserName { continue }
                let radical = alias.identityName.digitlessRadical
                var resolvedName: String
                repeat {
                    resolvedName = "\(radical)\(index)"
                    index += 1
                } while uniqueLowercaseNames.contains(resolvedName.lowercased())
                uniqueLowercaseNames.insert(resolvedName.lowercased())
                resolvedNames[alias] = resolvedName
            }
        }
        return resolvedNames
    }
}
