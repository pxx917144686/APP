import Foundation














extension DatabaseValueConvertible where Self: ReferenceConvertible, Self.ReferenceType: DatabaseValueConvertible {
    
    public var databaseValue: DatabaseValue {
        (self as! ReferenceType).databaseValue
    }
    
    public static func fromDatabaseValue(_ dbValue: DatabaseValue) -> Self? {
        ReferenceType.fromDatabaseValue(dbValue).flatMap { cast($0) }
    }
}

extension DatabaseValueConvertible
where
    Self: Decodable & ReferenceConvertible,
    Self.ReferenceType: DatabaseValueConvertible
{
    public static func fromDatabaseValue(_ databaseValue: DatabaseValue) -> Self? {
        
        return ReferenceType.fromDatabaseValue(databaseValue).flatMap { cast($0) }
    }
}

extension DatabaseValueConvertible
where
    Self: Encodable & ReferenceConvertible,
    Self.ReferenceType: DatabaseValueConvertible
{
    public var databaseValue: DatabaseValue {
        
        return (self as! ReferenceType).databaseValue
    }
}
