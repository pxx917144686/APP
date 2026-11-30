











public final class TableAlteration {
    let name: String
    
    enum TableAlterationKind {
        case add(ColumnDefinition)
        case addColumnLiteral(SQL)
        case rename(old: String, new: String)
        case drop(String)
    }
    
    var alterations: [TableAlterationKind] = []
    
    init(name: String) {
        self.name = name
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @discardableResult
    public func add(column name: String, _ type: Database.ColumnType? = nil) -> ColumnDefinition {
        let column = ColumnDefinition(name: name, type: type)
        alterations.append(.add(column))
        return column
    }
    
    
    
    
    
    
    
    
    
    
    
    public func addColumn(sql: String) {
        alterations.append(.addColumnLiteral(SQL(sql: sql)))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    public func addColumn(literal: SQL) {
        alterations.append(.addColumnLiteral(literal))
    }
    
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func rename(column name: String, to newName: String) {
        _rename(column: name, to: newName)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func drop(column name: String) {
        _drop(column: name)
    }
#else
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func rename(column name: String, to newName: String) {
        _rename(column: name, to: newName)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @available(iOS 15, macOS 12, tvOS 15, watchOS 8, *) 
    public func drop(column name: String) {
        _drop(column: name)
    }
#endif
    
    private func _rename(column name: String, to newName: String) {
        alterations.append(.rename(old: name, new: newName))
    }
    
    private func _drop(column name: String) {
        alterations.append(.drop(name))
    }
}



@available(*, unavailable)
extension TableAlteration: Sendable { }
