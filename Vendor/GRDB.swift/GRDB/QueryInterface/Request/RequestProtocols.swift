import Foundation




public protocol TypedRequest<RowDecoder> {
    
    
    
    
    
    
    
    associatedtype RowDecoder
}


























public protocol SelectionRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func selectWhenConnected(
        _ selection: @escaping @Sendable (Database) throws -> [any SQLSelectable]
    ) -> Self
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func annotatedWhenConnected(
        with selection: @escaping @Sendable (Database) throws -> [any SQLSelectable]
    ) -> Self
}

extension SelectionRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func select(_ selection: [any SQLSelectable]) -> Self {
        let selection = selection.map(\.sqlSelection)
        return selectWhenConnected { _ in selection }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func select(_ selection: any SQLSelectable...) -> Self {
        select(selection)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func select(sql: String, arguments: StatementArguments = StatementArguments()) -> Self {
        select(SQL(sql: sql, arguments: arguments))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func select(literal sqlLiteral: SQL) -> Self {
        
        select(sqlLiteral)
    }
    
    
    
    
    
    
    
    
    
    
    public func annotated(with selection: [any SQLSelectable]) -> Self {
        let selection = selection.map(\.sqlSelection)
        return annotatedWhenConnected(with: { _ in selection })
    }
    
    
    
    
    
    
    
    
    
    
    public func annotated(with selection: any SQLSelectable...) -> Self {
        annotated(with: selection)
    }
}

extension SelectionRequest where Self: TypedRequest, Self.RowDecoder: TableRecord {
    public typealias DatabaseComponents = RowDecoder.DatabaseComponents
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func select(
        _ selection: (DatabaseComponents) throws -> any SQLSelectable
    ) rethrows -> Self {
        try select(selection(Self.RowDecoder.databaseComponents))
    }

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func select(
        _ selection: (DatabaseComponents) throws -> [any SQLSelectable]
    ) rethrows -> Self {
        try select(selection(Self.RowDecoder.databaseComponents))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func annotated(
        with selection: (DatabaseComponents) throws -> any SQLSelectable
    ) rethrows -> Self {
        try annotated(with: selection(Self.RowDecoder.databaseComponents))
    }

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func annotated(
        with selection: (DatabaseComponents) throws -> [any SQLSelectable]
    ) rethrows -> Self {
        try annotated(with: selection(Self.RowDecoder.databaseComponents))
    }
}
























public protocol FilteredRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func filterWhenConnected(
        _ predicate: @escaping @Sendable (Database) throws -> any SQLExpressible
    ) -> Self
}

extension FilteredRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter(_ predicate: some SQLSpecificExpressible) -> Self {
        let predicate = predicate.sqlExpression
        return filterWhenConnected { _ in predicate }
    }
    
    
    
    
    
    
    
    
    
    
    public func filter(sql: String, arguments: StatementArguments = StatementArguments()) -> Self {
        filter(SQL(sql: sql, arguments: arguments))
    }
    
    
    
    
    
    
    
    
    
    
    
    public func filter(literal sqlLiteral: SQL) -> Self {
        
        filter(sqlLiteral)
    }
    
    
    public func none() -> Self {
        filterWhenConnected { _ in false }
    }
  
  
  
  
  public func all() -> Self {
      self
  }
}

extension FilteredRequest where Self: TypedRequest, Self.RowDecoder: TableRecord {
    public typealias DatabaseComponents = RowDecoder.DatabaseComponents
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter(
        _ predicate: (DatabaseComponents) throws -> any SQLSpecificExpressible
    ) rethrows -> Self {
        try filter(predicate(Self.RowDecoder.databaseComponents))
    }
}








































public protocol TableRequest {
    
    var databaseTableName: String { get }
    
    
    func _aliased(_ alias: TableAliasBase) -> Self
}

extension TableRequest where Self: TypedRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func aliased(_ alias: TableAlias<Void>) -> Self {
        self._aliased(alias)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func aliased(_ alias: TableAlias<RowDecoder>) -> Self {
        self._aliased(alias)
    }
}

extension TableRequest where Self: FilteredRequest, Self: TypedRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter(key: some DatabaseValueConvertible) -> Self {
        if key.databaseValue.isNull {
            return none()
        }
        return filter(keys: [key])
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter<Keys>(keys: Keys) -> Self
    where Keys: Collection, Keys.Element: DatabaseValueConvertible
    {
        
        
        
        
        
        
        if let recordType = RowDecoder.self as? any EncodableRecord.Type {
            if Keys.Element.self == Data.self || Keys.Element.self == Optional<Data>.self {
                let datas = keys.compactMap { ($0 as! Data?) }
                if datas.isEmpty {
                    
                    return none()
                }
                
                return filterWhenConnected(keys: { [databaseTableName] db in
                    let column = try db.filteringPrimaryKeyColumn(databaseTableName)
                    let strategy = recordType.databaseDataEncodingStrategy(for: column)
                    let expressions = try datas.map { try strategy.encode($0).sqlExpression }
                    return expressions
                })
            } else if Keys.Element.self == Date.self || Keys.Element.self == Optional<Date>.self {
                let dates = keys.compactMap { ($0 as! Date?) }
                if dates.isEmpty {
                    
                    return none()
                }
                
                return filterWhenConnected(keys: { [databaseTableName] db in
                    let column = try db.filteringPrimaryKeyColumn(databaseTableName)
                    let strategy = recordType.databaseDateEncodingStrategy(for: column)
                    let expressions = dates.map { strategy.encode($0).sqlExpression }
                    return expressions
                })
            } else if Keys.Element.self == UUID.self || Keys.Element.self == Optional<UUID>.self {
                let uuids = keys.compactMap { ($0 as! UUID?) }
                if uuids.isEmpty {
                    
                    return none()
                }
                
                return filterWhenConnected(keys: { [databaseTableName] db in
                    let column = try db.filteringPrimaryKeyColumn(databaseTableName)
                    let strategy = recordType.databaseUUIDEncodingStrategy(for: column)
                    let expressions = uuids.map { strategy.encode($0).sqlExpression }
                    return expressions
                })
            }
        }
        
        let expressions = keys.map { $0.sqlExpression }
        if expressions.isEmpty {
            
            return none()
        }
        return filterWhenConnected(keys: { _ in expressions })
    }
    
    
    
    
    
    
    
    fileprivate func filterWhenConnected(keys: @escaping @Sendable (Database) throws -> [SQLExpression]) -> Self {
        let databaseTableName = self.databaseTableName
        return filterWhenConnected { db in
            
            
            let expressions = try keys(db)
            let column = try db.filteringPrimaryKeyColumn(databaseTableName)
            return SQLCollection.array(expressions).contains(Column(column).sqlExpression)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter(key: [String: (any DatabaseValueConvertible)?]?) -> Self {
        guard let key else {
            return none()
        }
        return filter(keys: [key])
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter(keys: [[String: (any DatabaseValueConvertible)?]]) -> Self {
        if keys.isEmpty {
            return none()
        }
        
        
        let keys = keys.map { key in
            key.mapValues { $0?.databaseValue ?? .null }
        }
        
        let databaseTableName = self.databaseTableName
        return filterWhenConnected { db in
            try keys
                .map { key in
                    
                    
                    
                    guard let columns = try db.columnsForUniqueKey(key.keys, in: databaseTableName) else {
                        if (try? db.viewExists(databaseTableName)) == true {
                            fatalError("""
                                database view \(databaseTableName) has no unique key on column(s) \
                                \(key.keys.sorted().joined(separator: ", "))
                                """)
                        } else {
                            fatalError("""
                                table \(databaseTableName) has no unique key on column(s) \
                                \(key.keys.sorted().joined(separator: ", "))
                                """)
                        }
                    }
                    
                    let lowercaseColumns = columns.map { $0.lowercased() }
                    return key
                        
                        .sorted { (kv1, kv2) in
                            guard let index1 = lowercaseColumns.firstIndex(of: kv1.key.lowercased()) else {
                                
                                
                                return false
                            }
                            guard let index2 = lowercaseColumns.firstIndex(of: kv2.key.lowercased()) else {
                                
                                
                                return true
                            }
                            return index1 < index2
                        }
                        .map { (column, value) in Column(column) == value }
                        .joined(operator: .and)
                }
                .joined(operator: .or)
        }
    }
}

extension TableRequest
where Self: FilteredRequest,
      Self: TypedRequest,
      RowDecoder: Identifiable,
      RowDecoder.ID: DatabaseValueConvertible
{
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter(id: RowDecoder.ID) -> Self {
        filter(key: id)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func filter(ids: some Collection<RowDecoder.ID>) -> Self {
        filter(keys: ids)
    }
}

extension TableRequest where Self: OrderedRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func orderByPrimaryKey() -> Self {
        let tableName = self.databaseTableName
        return orderWhenConnected { db in
            try db.primaryKey(tableName).columns.map(SQLExpression.column)
        }
    }
}

extension TableRequest where Self: AggregatingRequest {
    
    
    
    public func groupByPrimaryKey() -> Self {
        let tableName = self.databaseTableName
        return groupWhenConnected { db in
            let primaryKey = try db.primaryKey(tableName)
            if let rowIDColumn = primaryKey.rowIDColumn {
                
                
                
                
                
                return [Column(rowIDColumn)]
            } else if primaryKey.tableHasRowID {
                
                
                
                
                
                return [.rowID]
            } else {
                
                
                
                
                
                return primaryKey.columns.map { Column($0) }
            }
        }
    }
}





























public protocol AggregatingRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func groupWhenConnected(
        _ expressions: @escaping @Sendable (Database) throws -> [any SQLExpressible]
    ) -> Self
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func havingWhenConnected(
        _ predicate: @escaping @Sendable (Database) throws -> any SQLExpressible
    ) -> Self
}

extension AggregatingRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func group(_ expressions: [any SQLExpressible]) -> Self {
        let expressions = expressions.map(\.sqlExpression)
        return groupWhenConnected { _ in expressions }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func group(_ expressions: any SQLExpressible...) -> Self {
        group(expressions)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func group(sql: String, arguments: StatementArguments = StatementArguments()) -> Self {
        group(SQL(sql: sql, arguments: arguments))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func group(literal sqlLiteral: SQL) -> Self {
        
        group(sqlLiteral)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func having(_ predicate: some SQLExpressible) -> Self {
        let predicate = predicate.sqlExpression
        return havingWhenConnected { _ in predicate }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func having(sql: String, arguments: StatementArguments = StatementArguments()) -> Self {
        having(SQL(sql: sql, arguments: arguments))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func having(literal sqlLiteral: SQL) -> Self {
        
        having(sqlLiteral)
    }
}

extension AggregatingRequest where Self: TypedRequest, Self.RowDecoder: TableRecord {
    public typealias DatabaseComponents = RowDecoder.DatabaseComponents
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func group(
        _ expression: (DatabaseComponents) throws -> any SQLExpressible
    ) rethrows -> Self {
        try group(expression(Self.RowDecoder.databaseComponents))
    }
    
    
    public func group(
        _ expressions: (DatabaseComponents) throws -> [any SQLExpressible]
    ) rethrows -> Self {
        try group(expressions(Self.RowDecoder.databaseComponents))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func having(
        _ predicate: (DatabaseComponents) throws -> any SQLExpressible
    ) rethrows -> Self {
        try having(predicate(Self.RowDecoder.databaseComponents))
    }
}
























public protocol OrderedRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func orderWhenConnected(
        _ orderings: @escaping @Sendable (Database) throws -> [any SQLOrderingTerm]
    ) -> Self
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func reversed() -> Self
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func unordered() -> Self
    
    
    
    
    
    
    
    func withStableOrder() -> Self
}

extension OrderedRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func order(_ orderings: any SQLOrderingTerm...) -> Self {
        let orderings = orderings.map(\.sqlOrdering)
        return orderWhenConnected { _ in orderings }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func order(_ orderings: [any SQLOrderingTerm]) -> Self {
        let orderings = orderings.map(\.sqlOrdering)
        return orderWhenConnected { _ in orderings }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    public func order(sql: String, arguments: StatementArguments = StatementArguments()) -> Self {
        order(SQL(sql: sql, arguments: arguments))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    public func order(literal sqlLiteral: SQL) -> Self {
        
        order(sqlLiteral)
    }
}

extension OrderedRequest where Self: TypedRequest, Self.RowDecoder: TableRecord {
    public typealias DatabaseComponents = RowDecoder.DatabaseComponents
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func order(
        _ ordering: (DatabaseComponents) throws -> any SQLOrderingTerm
    ) rethrows -> Self {
        try order(ordering(Self.RowDecoder.databaseComponents))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func order(
        _ orderings: (DatabaseComponents) throws -> [any SQLOrderingTerm]
    ) rethrows -> Self {
        try order(orderings(Self.RowDecoder.databaseComponents))
    }
}




























public protocol JoinableRequest<RowDecoder>: TypedRequest {
    
    func _including(all association: _SQLAssociation) -> Self
    
    
    
    
    func _including(optional association: _SQLAssociation) -> Self
    
    
    
    
    func _including(required association: _SQLAssociation) -> Self
    
    
    
    
    func _joining(optional association: _SQLAssociation) -> Self
    
    
    
    
    func _joining(required association: _SQLAssociation) -> Self
}

extension JoinableRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func including<A: AssociationToMany>(all association: A) -> Self where A.OriginRowDecoder == RowDecoder {
        _including(all: association._sqlAssociation)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func including<A: Association>(optional association: A) -> Self where A.OriginRowDecoder == RowDecoder {
        _including(optional: association._sqlAssociation)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func including<A: Association>(required association: A) -> Self where A.OriginRowDecoder == RowDecoder {
        _including(required: association._sqlAssociation)
    }
    
    
    
    public func joining<A: Association>(optional association: A) -> Self where A.OriginRowDecoder == RowDecoder {
        _joining(optional: association._sqlAssociation)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func joining<A: Association>(required association: A) -> Self where A.OriginRowDecoder == RowDecoder {
        _joining(required: association._sqlAssociation)
    }
}

extension JoinableRequest where Self: SelectionRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func annotated<A: Association>(withOptional association: A) -> Self where A.OriginRowDecoder == RowDecoder {
        
        let alias = TableAlias()
        let selection = association._sqlAssociation.destination.relation.selectionPromise
        return self
            .joining(optional: association.aliased(alias))
            .annotatedWhenConnected(with: { db in
                try selection.resolve(db).map { selection in
                    selection.qualified(with: alias)
                }
            })
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func annotated<A: Association>(withRequired association: A) -> Self where A.OriginRowDecoder == RowDecoder {
        
        let selection = association._sqlAssociation.destination.relation.selectionPromise
        let alias = TableAlias()
        return self
            .joining(required: association.aliased(alias))
            .annotatedWhenConnected(with: { db in
                try selection.resolve(db).map { selection in
                    selection.qualified(with: alias)
                }
            })
    }
}

















































































































public protocol DerivableRequest<RowDecoder>: AggregatingRequest, FilteredRequest,
                                              JoinableRequest, OrderedRequest,
                                              SelectionRequest, TableRequest
{
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func distinct() -> Self
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func with<RowDecoder>(_ cte: CommonTableExpression<RowDecoder>) -> Self
}












extension DerivableRequest {
    private func annotated(with aggregate: AssociationAggregate<RowDecoder>) -> Self {
        var request = self
        let expression = aggregate.prepare(&request)
        if let key = aggregate.key {
            return request.annotated(with: expression.forKey(key))
        } else {
            return request.annotated(with: expression)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func annotated(with aggregates: AssociationAggregate<RowDecoder>...) -> Self {
        annotated(with: aggregates)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func annotated(with aggregates: [AssociationAggregate<RowDecoder>]) -> Self {
        aggregates.reduce(self) { request, aggregate in
            request.annotated(with: aggregate)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func having(_ predicate: AssociationAggregate<RowDecoder>) -> Self {
        var request = self
        let expression = predicate.prepare(&request)
        return request.having(expression)
    }
}
