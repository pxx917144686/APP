import Foundation


extension NSData: DatabaseValueConvertible {
    
    
    public var databaseValue: DatabaseValue {
        (self as Data).databaseValue
    }
    
    
    
    
    
    
    
    
    
    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> Self? {
        guard let data = Data.fromDatabaseValue(dbValue) else {
            return nil
        }
        return cast(data)
    }
}
