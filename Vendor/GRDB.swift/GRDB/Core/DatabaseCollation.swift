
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





















public final class DatabaseCollation: Identifiable, Sendable {
    
    
    
    public struct ID: Hashable {
        var name: String
        
        
        
        
        
        
        
        public func hash(into hasher: inout Hasher) {
            hasher.combine(0)
        }
        
        
        public static func == (lhs: Self, rhs: Self) -> Bool {
            
            return sqlite3_stricmp(lhs.name, rhs.name) == 0
        }
    }
    
    
    
    typealias XCompare = @Sendable (
        _ length1: CInt,
        _ buffer1: UnsafeRawPointer,
        _ length2: CInt,
        _ buffer2: UnsafeRawPointer
    ) -> CInt
    
    
    public var id: ID { ID(name: name) }
    
    
    public let name: String
    let xCompare: XCompare
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public convenience init(_ name: String, function: @escaping @Sendable (String, String) -> ComparisonResult) {
        self.init(name, xCompare: { (length1, buffer1, length2, buffer2) in
            let string1 = String(decoding: UnsafeRawBufferPointer(start: buffer1, count: Int(length1)), as: UTF8.self)
            let string2 = String(decoding: UnsafeRawBufferPointer(start: buffer2, count: Int(length2)), as: UTF8.self)
            return CInt(function(string1, string2).rawValue)
        })
    }
    
    init(_ name: String, xCompare: @escaping XCompare) {
        self.name = name
        self.xCompare = xCompare
    }
}
