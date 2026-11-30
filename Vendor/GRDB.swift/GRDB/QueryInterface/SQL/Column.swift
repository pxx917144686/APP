

















public protocol ColumnExpression: SQLSpecificExpressible {
    
    
    
    
    
    
    var name: String { get }
}

extension ColumnExpression {
    
    public var sqlExpression: SQLExpression {
        .column(name)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var detached: SQLExpression {
        SQL(sql: name.quotedDatabaseIdentifier).sqlExpression
    }
}

extension ColumnExpression where Self == Column {
    
    
    
    
    
    
    
    
    public static var rowID: Self { Column.rowID }
}












































public struct Column: Sendable {
    
    public static let rowID = Column("rowid")
    
    public var name: String
    
    
    
    
    
    public init(_ name: String) {
        self.name = name
    }
    
    
    public init(_ codingKey: some CodingKey) {
        self.name = codingKey.stringValue
    }
}

extension Column: ColumnExpression { }










extension ColumnExpression where Self: RawRepresentable, Self.RawValue == String {
    public var name: String { rawValue }
}
