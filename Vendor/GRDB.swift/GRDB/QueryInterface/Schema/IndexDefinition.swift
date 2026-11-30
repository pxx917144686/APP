struct IndexDefinition {
    let name: String
    let table: String
    let expressions: [SQLExpression]
    let options: IndexOptions
    let condition: SQLExpression?
}


public struct IndexOptions: OptionSet, Sendable {
    public let rawValue: Int
    
    public init(rawValue: Int) { self.rawValue = rawValue }
    
    
    public static let ifNotExists = IndexOptions(rawValue: 1 << 0)
    
    
    public static let unique = IndexOptions(rawValue: 1 << 1)
}

extension Database {
    static func defaultIndexName(on table: String, columns: [String]) -> String {
        "index_\(table)_on_\(columns.joined(separator: "_"))"
    }
}
