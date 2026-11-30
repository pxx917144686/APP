#if SQLITE_ENABLE_FTS5
extension TableRequest where Self: FilteredRequest {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func matching(_ pattern: FTS5Pattern?) -> Self {
        guard let pattern else {
            return none()
        }
        let alias = TableAlias()
        let matchExpression = SQLExpression.tableMatch(alias, pattern.sqlExpression)
        return self._aliased(alias).filter(matchExpression)
    }
}

extension TableRecord {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func matching(_ pattern: FTS5Pattern?) -> QueryInterfaceRequest<Self> {
        all().matching(pattern)
    }
}

extension ColumnExpression {
    
    
    
    
    
    public func match(_ pattern: FTS5Pattern) -> SQLExpression {
        .binary(.match, sqlExpression, pattern.sqlExpression)
    }
}
#endif
