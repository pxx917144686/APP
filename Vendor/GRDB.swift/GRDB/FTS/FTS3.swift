




























public struct FTS3 {
    
    public enum Diacritics: Sendable {
        
        
        
        
        case keep
        
        
        
        case removeLegacy
        
        #if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
        
        
        case remove
        #else
        
        
        @available(iOS 14, macOS 10.16, tvOS 14, *) 
        case remove
        #endif
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    public init() { }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func tokenize(
        _ string: String,
        withTokenizer tokenizer: FTS3TokenizerDescriptor = .simple)
    throws -> [String]
    {
        try DatabaseQueue().inDatabase { db in
            var tokenizerChunks: [String] = []
            tokenizerChunks.append(tokenizer.name)
            for option in tokenizer.arguments {
                tokenizerChunks.append("\"\(option)\"")
            }
            let tokenizerSQL = tokenizerChunks.joined(separator: ", ")
            try db.execute(sql: "CREATE VIRTUAL TABLE tokens USING fts3tokenize(\(tokenizerSQL))")
            return try String.fetchAll(db, sql: """
                SELECT token FROM tokens WHERE input = ? ORDER BY position
                """, arguments: [string])
        }
    }
}

extension FTS3: VirtualTableModule {
    public var moduleName: String { "fts3" }
    
    public func makeTableDefinition(configuration: VirtualTableConfiguration) -> FTS3TableDefinition {
        FTS3TableDefinition()
    }
    
    public func moduleArguments(for definition: FTS3TableDefinition, in db: Database) -> [String] {
        var arguments = definition.columns
        if let tokenizer = definition.tokenizer {
            if tokenizer.arguments.isEmpty {
                arguments.append("tokenize=\(tokenizer.name)")
            } else {
                arguments.append(
                    "tokenize=\(tokenizer.name) " + tokenizer.arguments
                        .map { "\"\($0)\"" as String }
                        .joined(separator: " "))
            }
        }
        return arguments
    }
    
    public func database(_ db: Database, didCreate tableName: String, using definition: FTS3TableDefinition) { }
}












public final class FTS3TableDefinition {
    fileprivate var columns: [String] = []
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var tokenizer: FTS3TokenizerDescriptor?
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func column(_ name: String) {
        columns.append(name)
    }
}



@available(*, unavailable)
extension FTS3TableDefinition: Sendable { }
