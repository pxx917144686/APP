import Foundation


extension NSString: DatabaseValueConvertible {
    
    
    public var databaseValue: DatabaseValue {
        (self as String).databaseValue
    }
    
    
    
    
    
    
    
    
    
    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> Self? {
        guard let string = String.fromDatabaseValue(dbValue) else {
            return nil
        }
        return self.init(string: string)
    }
}
