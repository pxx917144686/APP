import Foundation


extension NSNull: DatabaseValueConvertible {
    
    
    public var databaseValue: DatabaseValue { .null }
    
    
    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> Self? { nil }
}
