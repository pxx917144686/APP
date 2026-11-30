

















public struct FTS3Pattern: Sendable {
    
    
    
    public let rawPattern: String
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public init(rawPattern: String) throws {
        
        
        
        
        
        do {
            try DatabaseQueue().inDatabase { db in
                try db.execute(literal: """
                    CREATE VIRTUAL TABLE documents USING fts3();
                    SELECT * FROM documents WHERE content MATCH \(rawPattern);
                    """)
            }
        } catch let error as DatabaseError {
            
            throw DatabaseError(resultCode: error.extendedResultCode, message: error.message)
        }
        
        
        self.rawPattern = rawPattern
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    public init?(matchingAnyTokenIn string: String) {
        guard let tokens = try? FTS3.tokenize(string, withTokenizer: .simple),
              !tokens.isEmpty
        else { return nil }
        try? self.init(rawPattern: tokens.joined(separator: " OR "))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    public init?(matchingAllTokensIn string: String) {
        guard let tokens = try? FTS3.tokenize(string, withTokenizer: .simple),
              !tokens.isEmpty
        else { return nil }
        try? self.init(rawPattern: tokens.joined(separator: " "))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public init?(matchingAllPrefixesIn string: String) {
        guard let tokens = try? FTS3.tokenize(string, withTokenizer: .simple),
              !tokens.isEmpty
        else { return nil }
        try? self.init(rawPattern: tokens.map { "\($0)*" }.joined(separator: " "))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    public init?(matchingPhrase string: String) {
        guard let tokens = try? FTS3.tokenize(string, withTokenizer: .simple),
              !tokens.isEmpty
        else { return nil }
        try? self.init(rawPattern: "\"" + tokens.joined(separator: " ") + "\"")
    }
}

extension FTS3Pattern: DatabaseValueConvertible {
    public var databaseValue: DatabaseValue {
        rawPattern.databaseValue
    }
    
    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> FTS3Pattern? {
        String
            .fromDatabaseValue(dbValue)
            .flatMap { try? FTS3Pattern(rawPattern: $0) }
    }
}
