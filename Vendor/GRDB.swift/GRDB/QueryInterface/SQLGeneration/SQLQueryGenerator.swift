
struct SQLQueryGenerator: Refinable {
    fileprivate private(set) var relation: SQLQualifiedRelation
    private let singleResult: Bool
    
    private let prefetchedAssociations: [_SQLAssociation]
    
    
    
    
    
    init(
        relation: SQLRelation,
        forSingleResult singleResult: Bool = false)
    {
        self.relation = SQLQualifiedRelation(relation)
        self.prefetchedAssociations = relation.prefetchedAssociations
        self.singleResult = singleResult
    }
    
    func requestSQL(_ context: SQLGenerationContext) throws -> String {
        let context = context.subqueryContext(aliases: relation.allAliases, ctes: relation.ctes)
        
        var sql = try commonTableExpressionsPrefix(context)
        sql += "SELECT"
        
        if relation.isDistinct {
            sql += " DISTINCT"
        }
        
        let selection = try relation.selectionPromise.resolve(context.db)
        GRDBPrecondition(!selection.isEmpty, "Can't generate SQL with an empty selection")
        sql += " "
        sql += try selection
            .map { try $0.sql(context) }
            .joined(separator: ", ")
        
        sql += " FROM "
        sql += try relation.source.sql(context)
        
        if relation.joins.isEmpty == false {
            let sourceAlias = relation.source.alias
            for (_, join) in relation.joins {
                sql += " "
                sql += try join.sql(context, leftAlias: sourceAlias)
            }
        }
        
        let filter = try relation.filterPromise?.resolve(context.db)
        if let filter {
            sql += " WHERE "
            sql += try filter.sql(context)
        }
        
        let groupExpressions = try relation.groupPromise?.resolve(context.db) ?? []
        if !groupExpressions.isEmpty {
            sql += " GROUP BY "
            sql += try groupExpressions
                .map { try $0.sql(context) }
                .joined(separator: ", ")
        }
        
        if let havingExpression = try relation.havingExpressionPromise?.resolve(context.db) {
            sql += " HAVING "
            sql += try havingExpression.sql(context)
        }
        
        let orderings = try relation.ordering.resolve(context.db)
        if !orderings.isEmpty {
            sql += " ORDER BY "
            sql += try orderings
                .map { try $0.sql(context) }
                .joined(separator: ", ")
        }
        
        var limit = relation.limit
        if try limit == nil && singleResult && !expectsSingleResult(
            context.db,
            selection: selection,
            filter: filter,
            groupExpressions: groupExpressions)
        {
            limit = SQLLimit(limit: 1, offset: limit?.offset)
        }
        
        if let limit {
            sql += " LIMIT "
            sql += limit.sql
        }
        
        return sql
    }
    
    func makePreparedRequest(_ db: Database) throws -> PreparedRequest {
        try PreparedRequest(
            statement: makeStatement(db),
            adapter: rowAdapter(SQLGenerationContext(db, ctes: relation.ctes)))
    }
    
    
    func columnCount(_ db: Database) throws -> Int {
        try relation
            .selectionPromise
            .resolve(db)
            .columnCount(SQLGenerationContext(db, ctes: relation.ctes))
    }
    
    
    func makeStatement(_ db: Database) throws -> Statement {
        
        let context = SQLGenerationContext(db)
        let sql = try requestSQL(context)
        
        
        let statement = try db.makeStatement(sql: sql)
        statement.arguments = context.arguments
        
        
        
        statement.databaseRegion = try optimizedSelectedRegion(db, statement.databaseRegion)
        
        if !statement.databaseRegion.isEmpty {
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            let region = try prefetchedRegion(
                db,
                associations: prefetchedAssociations,
                from: relation.source.tableName)
            statement.databaseRegion.formUnion(region)
        }
        
        return statement
    }
    
    
    
    
    
    private func optimizedSelectedRegion(_ db: Database, _ selectedRegion: DatabaseRegion) throws -> DatabaseRegion {
        var optimizedRegion = selectedRegion
        
        
        let tableName = relation.source.tableName
        guard try db.tableExists(tableName) else { 
            return optimizedRegion
        }
        
        
        
        
        
        
        if let filter = try relation.filterPromise?.resolve(db),
           let rowIDs = try filter.identifyingRowIDs(db, for: relation.source.alias)
        {
            optimizedRegion = optimizedRegion.tableIntersection(tableName, rowIds: rowIDs)
        }
        
        return optimizedRegion
    }
    
    
    
    private func expectsSingleResult(
        _ db: Database,
        selection: [SQLSelection],
        filter: SQLExpression?,
        groupExpressions: [SQLExpression])
    throws -> Bool
    {
        if relation.joins.isEmpty == false {
            
            return false
        }
        
        
        let tableName = relation.source.tableName
        if try db.tableExists(tableName), 
           let identifyingColums = try filter?.identifyingColums(db, for: relation.source.alias),
           try db.table(tableName, hasUniqueKey: identifyingColums)
        {
            
            return true
        }
        
        
        if groupExpressions.isEmpty && selection.contains(where: \.isAggregate) {
            
            return true
        }
        
        return false
    }
    
    
    
    func makeDeleteStatement(_ db: Database, selection: [any SQLSelectable] = []) throws -> Statement {
        switch try grouping(db) {
        case .none:
            guard relation.joins.isEmpty else {
                return try makeTrivialDeleteStatement(db, selection: selection)
            }
            
            let context = SQLGenerationContext(db, aliases: relation.allAliases, ctes: relation.ctes)
            
            var sql = try commonTableExpressionsPrefix(context)
            sql += try "DELETE FROM " + relation.source.sql(context)
            
            if let filter = try relation.filterPromise?.resolve(db) {
                sql += " WHERE "
                sql += try filter.sql(context)
            }
            
            if let limit = relation.limit {
                let orderings = try relation.ordering.resolve(db)
                if !orderings.isEmpty {
                    sql += " ORDER BY "
                    sql += try orderings
                        .map { try $0.sql(context) }
                        .joined(separator: ", ")
                }
                sql += " LIMIT " + limit.sql
            }
            
            return try makeStatement(
                db, sql: sql,
                arguments: context.arguments,
                returning: selection,
                from: relation.source.tableName)
            
        case .unique:
            return try makeTrivialDeleteStatement(db, selection: selection)
            
        case .nonUnique:
            
            fatalError("Can't delete query with GROUP BY clause")
        }
    }
    
    
    
    private func makeTrivialDeleteStatement(_ db: Database, selection: [any SQLSelectable]) throws -> Statement {
        let tableName = relation.source.tableName
        let alias = TableAlias(tableName: tableName)
        let context = SQLGenerationContext(db, aliases: [alias])
        let subqueryContext = context.subqueryContext(aliases: relation.allAliases, ctes: relation.ctes)
        let primaryKey = SQLExpression.fastPrimaryKey
        let selectPrimaryKey = self.with {
            $0.relation = $0.relation.selectOnly([.expression(primaryKey)])
        }
        
        var sql = "DELETE FROM \(tableName.quotedDatabaseIdentifier) WHERE "
        sql += try alias[primaryKey].sql(context)
        sql += " IN ("
        sql += try selectPrimaryKey.requestSQL(subqueryContext)
        sql += ")"
        
        return try makeStatement(
            db, sql: sql,
            arguments: context.arguments,
            returning: selection,
            from: tableName)
    }
    
    
    
    
    
    func makeUpdateStatement(
        _ db: Database,
        conflictResolution: Database.ConflictResolution,
        assignments: [ColumnAssignment],
        selection: [any SQLSelectable] = [])
    throws -> Statement?
    {
        switch try grouping(db) {
        case .none:
            guard relation.joins.isEmpty else {
                return try makeTrivialUpdateStatement(
                    db,
                    conflictResolution: conflictResolution,
                    assignments: assignments,
                    selection: selection)
            }
            
            let context = SQLGenerationContext(db, aliases: relation.allAliases, ctes: relation.ctes)
            
            var sql = try commonTableExpressionsPrefix(context)
            sql += "UPDATE "
            
            if conflictResolution != .abort {
                sql += "OR \(conflictResolution.rawValue) "
            }
            
            sql += try relation.source.sql(context)
            
            let updateSQL = try assignments
                .compactMap { try $0.sql(context) }
                .joined(separator: ", ")
            if updateSQL.isEmpty {
                return nil
            }
            sql += " SET \(updateSQL)"
            
            if let filter = try relation.filterPromise?.resolve(db) {
                sql += " WHERE "
                sql += try filter.sql(context)
            }
            
            if let limit = relation.limit {
                let orderings = try relation.ordering.resolve(db)
                if !orderings.isEmpty {
                    sql += " ORDER BY "
                    sql += try orderings
                        .map { try $0.sql(context) }
                        .joined(separator: ", ")
                }
                sql += " LIMIT " + limit.sql
            }
            
            return try makeStatement(
                db, sql: sql,
                arguments: context.arguments,
                returning: selection,
                from: relation.source.tableName)
            
        case .unique:
            return try makeTrivialUpdateStatement(
                db,
                conflictResolution: conflictResolution,
                assignments: assignments,
                selection: selection)
            
        case .nonUnique:
            
            fatalError("Can't update query with GROUP BY clause")
        }
    }
    
    
    
    
    private func makeTrivialUpdateStatement(
        _ db: Database,
        conflictResolution: Database.ConflictResolution,
        assignments: [ColumnAssignment],
        selection: [any SQLSelectable])
    throws -> Statement?
    {
        let tableName = relation.source.tableName
        let alias = TableAlias(tableName: tableName)
        let context = SQLGenerationContext(db, aliases: [alias])
        let subqueryContext = context.subqueryContext(aliases: relation.allAliases, ctes: relation.ctes)
        let primaryKey = SQLExpression.fastPrimaryKey
        let selectPrimaryKey = self.with {
            $0.relation = $0.relation.selectOnly([.expression(primaryKey)])
        }
        
        
        var sql = "UPDATE "
        if conflictResolution != .abort {
            sql += "OR \(conflictResolution.rawValue) "
        }
        sql += tableName.quotedDatabaseIdentifier
        
        
        let updateSQL = try assignments
            .compactMap { try $0.sql(context) }
            .joined(separator: ", ")
        if updateSQL.isEmpty {
            return nil
        }
        sql += " SET \(updateSQL)"
        
        
        sql += " WHERE "
        sql += try alias[primaryKey].sql(context)
        sql += " IN ("
        sql += try selectPrimaryKey.requestSQL(subqueryContext)
        sql += ")"
        
        return try makeStatement(
            db, sql: sql,
            arguments: context.arguments,
            returning: selection,
            from: tableName)
    }
    
    
    private func makeStatement(
        _ db: Database,
        sql: String,
        arguments: StatementArguments,
        returning selection: [any SQLSelectable],
        from tableName: String)
    throws -> Statement
    {
        if selection.isEmpty {
            let statement = try db.makeStatement(sql: sql)
            statement.arguments = arguments
            return statement
        } else {
            
            
            
            
            let alias = TableAlias(tableName: tableName)
            let context = SQLGenerationContext(db, aliases: [alias])
            var sql = sql
            var arguments = arguments
            sql += " RETURNING "
            sql += try selection
                .map { try $0.sqlSelection.qualified(with: alias).sql(context) }
                .joined(separator: ", ")
            arguments += context.arguments
            let statement = try db.makeStatement(sql: sql)
            statement.arguments = arguments
            return statement
        }
    }
    
    private func commonTableExpressionsPrefix(_ context: SQLGenerationContext) throws -> String {
        if relation.ctes.isEmpty {
            return ""
        }
        
        var sql = "WITH "
        if relation.ctes.values.contains(where: \.isRecursive) {
            sql += "RECURSIVE "
        }
        sql += try relation.ctes
            .map { tableName, cte in
                var columnsSQL = ""
                if let columns = cte.columns, !columns.isEmpty {
                    columnsSQL = "("
                    columnsSQL += columns
                        .map(\.quotedDatabaseIdentifier)
                        .joined(separator: ", ")
                    columnsSQL += ")"
                }
                let cteContext = context.subqueryContext()
                let subquerySQL = try cte.sqlSubquery.sql(cteContext)
                return "\(tableName.quotedDatabaseIdentifier)\(columnsSQL) AS (\(subquerySQL))"
            }
            .joined(separator: ", ")
        sql += " "
        return sql
    }
    
    
    private enum GroupingInfo {
        
        case none
        
        case unique
        
        case nonUnique
    }
    
    
    private func grouping(_ db: Database) throws -> GroupingInfo {
        
        
        guard let groupExpressions = try relation.groupPromise?.resolve(db), groupExpressions.isEmpty == false else {
            return .none
        }
        
        
        let tableName = relation.source.tableName
        guard try db.tableExists(tableName) else { 
            return .nonUnique
        }
        
        var groupingColumns: Set<String> = []
        for expression in groupExpressions {
            guard let column = try expression.column(db, for: relation.source.alias, acceptsBijection: true) else {
                
                
                return .nonUnique
            }
            groupingColumns.insert(column)
        }
        
        
        
        if try db.table(tableName, hasUniqueKey: groupingColumns) {
            return .unique
        }
        
        
        
        return .nonUnique
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    private func rowAdapter(_ context: SQLGenerationContext) throws -> (any RowAdapter)? {
        try relation.rowAdapter(context, fromIndex: 0, rootRelation: true)?.adapter
    }
}





































private struct SQLQualifiedRelation: Sendable {
    
    var allAliases: [TableAliasBase] {
        joins.reduce(into: [source.alias].compactMap { $0 }) {
            $0.append(contentsOf: $1.value.relation.allAliases)
        }
    }
    
    
    let source: SQLQualifiedSource
    
    
    private var sourceSelectionPromise: DatabasePromise<[SQLSelection]>
    
    var isDistinct: Bool

    
    var selectionPromise: DatabasePromise<[SQLSelection]> {
        DatabasePromise { db in
            let selection = try sourceSelectionPromise.resolve(db)
            return try joins.values.reduce(into: selection) { selection, join in
                let joinedSelection = try join.relation.selectionPromise.resolve(db)
                selection.append(contentsOf: joinedSelection)
            }
        }
    }
    
    let filterPromise: DatabasePromise<SQLExpression>?
    
    
    private let sourceOrdering: SQLRelation.Ordering
    
    
    var ordering: SQLRelation.Ordering {
        joins.reduce(sourceOrdering) {
            $0.appending($1.value.relation.ordering)
        }
    }
    
    private(set) var joins: OrderedDictionary<String, SQLQualifiedJoin>
    let groupPromise: DatabasePromise<[SQLExpression]>?
    let havingExpressionPromise: DatabasePromise<SQLExpression>?
    let limit: SQLLimit?
    let ctes: OrderedDictionary<String, SQLCTE>

    init(_ relation: SQLRelation) {
        
        
        
        
        
        source = SQLQualifiedSource(relation.source)
        
        
        
        let sourceAlias = source.alias
        sourceSelectionPromise = relation.selectionPromise.map {
            $0.map { $0.qualified(with: sourceAlias) }
        }
        filterPromise = relation.filterPromise.map {
            $0.map { $0.qualified(with: sourceAlias) }
        }
        sourceOrdering = relation.ordering.qualified(with: sourceAlias)
        groupPromise = relation.groupPromise?.map {
            $0.map { $0.qualified(with: sourceAlias) }
        }
        havingExpressionPromise = relation.havingExpressionPromise.map {
            $0.map { $0.qualified(with: sourceAlias) }
        }
        
        
        
        joins = relation.children.compactMapValues { SQLQualifiedJoin($0) }
        
        
        limit = relation.limit
        isDistinct = relation.isDistinct
        ctes = relation.allCTEs
    }
    
    
    
    
    
    
    
    
    
    
    func rowAdapter(
        _ context: SQLGenerationContext,
        fromIndex startIndex: Int,
        rootRelation: Bool) throws
    -> (adapter: any RowAdapter, endIndex: Int)?
    {
        
        if rootRelation && joins.isEmpty {
            return nil
        }
        
        
        
        let sourceSelectionWidth = try sourceSelectionPromise.resolve(context.db).columnCount(context)
        
        
        
        var endIndex = startIndex + sourceSelectionWidth
        var scopes: [String: any RowAdapter] = [:]
        for (key, join) in joins {
            if let (joinAdapter, joinEndIndex) = try join
                .relation
                .rowAdapter(context, fromIndex: endIndex, rootRelation: false)
            {
                scopes[key] = joinAdapter
                endIndex = joinEndIndex
            }
        }
        
        
        if (rootRelation || sourceSelectionWidth == 0) && scopes.isEmpty {
            return nil
        }
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        let rangeAdapter = RangeRowAdapter(startIndex ..< (startIndex + sourceSelectionWidth))
        let adapter = rangeAdapter.addingScopes(scopes)
        
        return (adapter: adapter, endIndex: endIndex)
    }
    
    
    
    func selectOnly(_ selection: [SQLSelection]) -> Self {
        let qualifiedSelection = selection.map {
            $0.qualified(with: source.alias)
        }
        return with {
            $0.sourceSelectionPromise = DatabasePromise(value: qualifiedSelection)
            $0.isDistinct = false
            $0.joins = $0.joins.mapValues { join in
                join.with {
                    $0.relation = $0.relation.selectOnly([])
                }
            }
        }
    }
}

extension SQLQualifiedRelation: Refinable { }


private struct SQLQualifiedSource {
    var tableName: String
    var alias: TableAliasBase
    
    init(_ source: SQLSource) {
        self.tableName = source.tableName
        self.alias = source.alias ?? TableAlias(tableName: source.tableName)
        assert(alias.tableName == tableName)
    }
    
    func sql(_ context: SQLGenerationContext) throws -> String {
        if let aliasName = context.aliasName(for: alias) {
            return "\(tableName.quotedDatabaseIdentifier) \(aliasName.quotedDatabaseIdentifier)"
        } else {
            return "\(tableName.quotedDatabaseIdentifier)"
        }
    }
}


private struct SQLQualifiedJoin: Refinable {
    enum Kind: String {
        case leftJoin = "LEFT JOIN"
        case innerJoin = "JOIN"
        
        init?(_ kind: SQLRelation.Child.Kind) {
            switch kind {
            case .oneRequired:
                self = .innerJoin
            case .oneOptional:
                self = .leftJoin
            case .all, .bridge:
                
                return nil
            }
        }
    }
    
    var kind: Kind
    var condition: SQLAssociationCondition
    var relation: SQLQualifiedRelation
    
    init?(_ child: SQLRelation.Child) {
        guard let kind = Kind(child.kind) else {
            return nil
        }
        self.kind = kind
        self.condition = child.condition
        self.relation = SQLQualifiedRelation(child.relation)
    }
    
    func sql(_ context: SQLGenerationContext, leftAlias: TableAliasBase) throws -> String {
        try sql(context, leftAlias: leftAlias, allowingInnerJoin: true)
    }
    
    private func sql(
        _ context: SQLGenerationContext,
        leftAlias: TableAliasBase,
        allowingInnerJoin allowsInnerJoin: Bool)
    throws -> String
    {
        var allowsInnerJoin = allowsInnerJoin
        
        switch self.kind {
        case .innerJoin:
            guard allowsInnerJoin else {
                
                
                
                
                
                fatalError("Not implemented: chaining a required association behind an optional association")
            }
        case .leftJoin:
            allowsInnerJoin = false
        }
        
        
        var sql = try "\(kind.rawValue) \(relation.source.sql(context))"
        
        
        let rightAlias = relation.source.alias
        var conditions: [SQLExpression] = []
        
        if let expression = try condition.joinExpression(context.db,
                                                         leftAlias: leftAlias,
                                                         rightAlias: rightAlias)
        {
            conditions.append(expression)
        }
        
        if let filter = try relation.filterPromise?.resolve(context.db) {
            conditions.append(filter.qualified(with: rightAlias))
        }
        
        if conditions.isEmpty == false {
            sql += " ON "
            sql += try conditions
                .joined(operator: .and)
                .sql(context)
        }
        
        for (_, join) in relation.joins {
            
            sql += try " \(join.sql(context, leftAlias: rightAlias, allowingInnerJoin: allowsInnerJoin))"
        }
        
        return sql
    }
}
