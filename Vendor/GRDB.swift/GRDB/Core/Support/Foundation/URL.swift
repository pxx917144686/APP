import Foundation


extension NSURL: DatabaseValueConvertible {
    
    
    public var databaseValue: DatabaseValue {
        #if !canImport(Darwin)
            absoluteString.databaseValue
        #else
            absoluteString?.databaseValue ?? .null
        #endif
    }
    
    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> Self? {
        guard let string = String.fromDatabaseValue(dbValue) else {
            return nil
        }
        return cast(URL(string: string))
    }
}


extension URL: DatabaseValueConvertible { }
