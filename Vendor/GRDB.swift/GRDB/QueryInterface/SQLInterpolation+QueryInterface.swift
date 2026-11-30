extension SQLInterpolation {
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ table: (some TableRecord).Type) {
        appendLiteral(table.databaseTableName.quotedDatabaseIdentifier)
    }
    
    
    
    
    
    @_disfavoredOverload
    public mutating func appendInterpolation(_ table: any TableRecord.Type) {
        appendLiteral(table.databaseTableName.quotedDatabaseIdentifier)
    }
    
    
    
    
    
    
    @_disfavoredOverload
    public mutating func appendInterpolation<T>(_ table: Table<T>) {
        appendLiteral(table.tableName.quotedDatabaseIdentifier)
    }
    
    
    
    
    
    
    public mutating func appendInterpolation(tableOf record: some TableRecord) {
        appendInterpolation(type(of: record))
    }
    
    
    
    
    
    
    public mutating func appendInterpolation(identifier: String) {
        appendLiteral(identifier.quotedDatabaseIdentifier)
    }
    
    
    
    
    
    
    @_disfavoredOverload
    public mutating func appendInterpolation(tableOf record: any TableRecord) {
        appendInterpolation(type(of: record))
    }
    
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(columnsOf recordType: (some TableRecord).Type, tableAlias: String? = nil) {
        
        
        
        let alias = TableAlias(
            tableName: recordType.databaseTableName,
            userName: tableAlias ?? recordType.databaseTableName)
        elements.append(contentsOf: recordType.databaseSelection
                            .map { CollectionOfOne(.selection($0.sqlSelection.qualified(with: alias))) }
                            .joined(separator: CollectionOfOne(.sql(", "))))
    }
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ selection: some SQLSelectable) {
        elements.append(.selection(selection.sqlSelection))
    }
    
    
    
    
    
    
    
    @_disfavoredOverload
    public mutating func appendInterpolation(_ selection: (any SQLSelectable)?) {
        if let selection {
            elements.append(.selection(selection.sqlSelection))
        } else {
            appendLiteral("NULL")
        }
    }
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ orderingTerm: some SQLOrderingTerm) {
        elements.append(.ordering(orderingTerm.sqlOrdering))
    }
    
    
    
    
    
    
    
    @_disfavoredOverload
    public mutating func appendInterpolation(_ orderingTerm: any SQLOrderingTerm) {
        elements.append(.ordering(orderingTerm.sqlOrdering))
    }
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ expressible: some SQLExpressible
                                                               & SQLSelectable
                                                               & SQLOrderingTerm)
    {
        elements.append(.expression(expressible.sqlExpression))
    }
    
    
    
    
    
    
    
    @_disfavoredOverload
    public mutating func appendInterpolation(_ expressible: (any SQLExpressible)?) {
        if let expressible {
            elements.append(.expression(expressible.sqlExpression))
        } else {
            appendLiteral("NULL")
        }
    }
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ key: some CodingKey) {
        appendInterpolation(Column(key.stringValue))
    }
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ key: some CodingKey
                                                       & SQLExpressible
                                                       & SQLSelectable
                                                       & SQLOrderingTerm)
    {
        appendInterpolation(Column(key.stringValue))
    }
    
    
    
    
    
    
    
    @_disfavoredOverload
    public mutating func appendInterpolation(_ key: any CodingKey) {
        appendInterpolation(Column(key.stringValue))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ subquery: some SQLSubqueryable
                                                            & SQLExpressible
                                                            & SQLSelectable
                                                            & SQLOrderingTerm)
    {
        elements.append(.subquery(subquery.sqlSubquery))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(
        _ sequence: some Sequence<some SQLExpressible>
    ) {
        let e: [SQL.Element] = sequence.map { .expression($0.sqlExpression) }
        if e.isEmpty {
            appendLiteral("(SELECT NULL WHERE NULL)")
        } else {
            appendLiteral("(")
            elements.append(contentsOf: e.map(CollectionOfOne.init(_:)).joined(separator: CollectionOfOne(.sql(","))))
            appendLiteral(")")
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(
        _ sequence: some Sequence<any SQLExpressible>
    ) {
        appendInterpolation(sequence.lazy.map(\.sqlExpression))
    }
    
    
    
    public mutating func appendInterpolation<S>(_ expressible: S)
    where S: SQLExpressible, S: Sequence, S.Element: SQLExpressible
    {
        elements.append(.expression(expressible.sqlExpression))
    }
    
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ cte: CommonTableExpression<some Any>) {
        elements.append(.sql(cte.tableName.quotedDatabaseIdentifier))
    }
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(definitionFor cte: CommonTableExpression<some Any>) {
        elements.append(.sql(cte.tableName.quotedDatabaseIdentifier))
        
        if let columns = cte.cte.columns, !columns.isEmpty {
            let columnsSQL = "("
                + columns.map(\.quotedDatabaseIdentifier).joined(separator: ", ")
                + ")"
            elements.append(.sql(columnsSQL))
        }
        
        elements.append(.sql(" AS ("))
        elements.append(.subquery(cte.cte.sqlSubquery))
        elements.append(.sql(")"))
    }
    
    
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ collation: DatabaseCollation) {
        elements.append(.sql(collation.name))
    }
    
    
    
    
    
    
    
    public mutating func appendInterpolation(_ collation: Database.CollationName) {
        elements.append(.sql(collation.rawValue))
    }
}
