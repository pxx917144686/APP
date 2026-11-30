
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

import Foundation




























public struct JSONDumpFormat: Sendable {
    
    
    
    
    
    
    
    
    
    
    
    
    public static var defaultEncoder: JSONEncoder {
        
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf",
            negativeInfinity: "-inf",
            nan: "nan")
        encoder.dataEncodingStrategy = .base64
        return encoder
    }
    
    
    public var encoder: JSONEncoder
    
    var firstRow = true
    
    
    
    
    
    
    public init(encoder: JSONEncoder = JSONDumpFormat.defaultEncoder) {
        self.encoder = encoder
    }
}

extension JSONDumpFormat: DumpFormat {
    public mutating func writeRow(
        _ db: Database,
        statement: Statement,
        to stream: inout DumpStream)
    throws {
        if firstRow {
            firstRow = false
            stream.write("[")
            if encoder.outputFormatting.contains(.prettyPrinted) {
                stream.write("\n")
            }
        } else {
            stream.write(",\n")
        }
        
        if encoder.outputFormatting.contains(.prettyPrinted) {
            stream.write("  ")
        }
        stream.write("{")
        let sqliteStatement = statement.sqliteStatement
        var first = true
        for index in 0..<sqlite3_column_count(sqliteStatement) {
            
            let column = String(cString: sqlite3_column_name(sqliteStatement, index))
            if column.starts(with: "grdb_") {
                continue
            }
            
            if first {
                first = false
            } else {
                stream.write(",")
            }
            
            if encoder.outputFormatting.contains(.prettyPrinted) {
                stream.write("\n    ")
            }
            try stream.write(formattedValue(column))
            stream.write(":")
            try stream.write(formattedValue(db, in: sqliteStatement, at: index))
        }
        if encoder.outputFormatting.contains(.prettyPrinted) {
            stream.write("\n  ")
        }
        stream.write("}")
    }
    
    public mutating func finalize(
        _ db: Database,
        statement: Statement,
        to stream: inout DumpStream)
    {
        if firstRow {
            if !statement.columnNames.isEmpty {
                stream.writeln("[]")
            }
        } else {
            if encoder.outputFormatting.contains(.prettyPrinted) {
                stream.write("\n")
            }
            stream.writeln("]")
        }
        firstRow = true
    }
    
    private func formattedValue(_ db: Database, in sqliteStatement: SQLiteStatement, at index: CInt) throws -> String {
        switch sqlite3_column_type(sqliteStatement, index) {
        case SQLITE_NULL:
            return "null"
            
        case SQLITE_INTEGER:
            return try formattedValue(Int64(sqliteStatement: sqliteStatement, index: index))
            
        case SQLITE_FLOAT:
            return try formattedValue(Double(sqliteStatement: sqliteStatement, index: index))
            
        case SQLITE_BLOB:
            return try formattedValue(Data(sqliteStatement: sqliteStatement, index: index))
            
        case SQLITE_TEXT:
            return try formattedValue(String(sqliteStatement: sqliteStatement, index: index))
            
        default:
            return ""
        }
    }
    
    private func formattedValue(_ value: some Encodable) throws -> String {
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }
}

extension DumpFormat where Self == JSONDumpFormat {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func json(encoder: JSONEncoder = JSONDumpFormat.defaultEncoder) -> Self {
        JSONDumpFormat(encoder: encoder)
    }
}
