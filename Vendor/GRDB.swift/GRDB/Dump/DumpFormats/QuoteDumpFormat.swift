
#if GRDBCIPHER 
import SQLCipher
#elseif GRDBFRAMEWORK 
import SQLite3
#elseif GRDBCUSTOMSQLITE 
#elseif SQLCipher
import SQLCipher
#else 
import GRDBSQLite
#endif












public struct QuoteDumpFormat: Sendable {
    
    
    public var header: Bool
    
    
    public var separator: String
    
    var firstRow = true
    
    
    
    
    
    
    
    public init(
        header: Bool = false,
        separator: String = ",")
    {
        self.header = header
        self.separator = separator
    }
}

extension QuoteDumpFormat: DumpFormat {
    public mutating func writeRow(
        _ db: Database,
        statement: Statement,
        to stream: inout DumpStream)
    {
        if firstRow {
            firstRow = false
            if header {
                stream.writeln(statement.columnNames
                    .map { try! $0.sqlExpression.quotedSQL(db) }
                    .joined(separator: separator))
            }
        }
        
        let sqliteStatement = statement.sqliteStatement
        var first = true
        for index in 0..<sqlite3_column_count(sqliteStatement) {
            
            let column = String(cString: sqlite3_column_name(sqliteStatement, index))
            if column.starts(with: "grdb_") { continue }
            
            if first {
                first = false
            } else {
                stream.write(separator)
            }
            
            let dbValue = DatabaseValue(sqliteStatement: sqliteStatement, index: index)
            try! stream.write(dbValue.sqlExpression.quotedSQL(db))
        }
        
        stream.write("\n")
    }
    
    public mutating func finalize(
        _ db: Database,
        statement: Statement,
        to stream: inout DumpStream)
    {
        firstRow = true
    }
}

extension DumpFormat where Self == QuoteDumpFormat {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func quote(header: Bool = false, separator: String = ",") -> Self {
        QuoteDumpFormat(header: header, separator: separator)
    }
}
