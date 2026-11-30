extension TableRequest where Self: FilteredRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func matching(_ pattern: FTS3Pattern?) -> Self {
        guard let pattern else {
            return none()
        }
        let alias = TableAlias()
        let matchExpression = SQLExpression.tableMatch(alias, pattern.sqlExpression)
        return self._aliased(alias).filter(matchExpression)
    }
}

extension TableRecord {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func matching(_ pattern: FTS3Pattern?) -> QueryInterfaceRequest<Self> {
        all().matching(pattern)
    }
}

extension ColumnExpression {
    
    
    
    
    
    
    
    public func match(_ pattern: FTS3Pattern?) -> SQLExpression {
        .binary(.match, sqlExpression, pattern?.sqlExpression ?? .null)
    }
}
