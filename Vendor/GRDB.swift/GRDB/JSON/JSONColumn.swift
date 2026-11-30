












































































public struct JSONColumn: ColumnExpression, SQLJSONExpressible, Sendable {
    public var name: String
    
    
    
    
    
    public init(_ name: String) {
        self.name = name
    }
    
    
    public init(_ codingKey: some CodingKey) {
        self.name = codingKey.stringValue
    }
}
