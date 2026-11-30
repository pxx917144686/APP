import Foundation

private struct DatabaseValueEncodingContainer: SingleValueEncodingContainer {
    let encode: (DatabaseValue) -> Void
    let jsonEncoder: JSONEncoder
    
    var codingPath: [any CodingKey] { [] }
    
    
    
    
    
    mutating func encodeNil() throws { encode(.null) }
    
    
    
    
    
    
    mutating func encode(_ value: Bool) throws { encode(value.databaseValue) }
    mutating func encode(_ value: Int) throws { encode(value.databaseValue) }
    mutating func encode(_ value: Int8) throws { encode(value.databaseValue) }
    mutating func encode(_ value: Int16) throws { encode(value.databaseValue) }
    mutating func encode(_ value: Int32) throws { encode(value.databaseValue) }
    mutating func encode(_ value: Int64) throws { encode(value.databaseValue) }
    mutating func encode(_ value: UInt) throws { encode(value.databaseValue) }
    mutating func encode(_ value: UInt8) throws { encode(value.databaseValue) }
    mutating func encode(_ value: UInt16) throws { encode(value.databaseValue) }
    mutating func encode(_ value: UInt32) throws { encode(value.databaseValue) }
    mutating func encode(_ value: UInt64) throws { encode(value.databaseValue) }
    mutating func encode(_ value: Float) throws { encode(value.databaseValue) }
    mutating func encode(_ value: Double) throws { encode(value.databaseValue) }
    mutating func encode(_ value: String) throws { encode(value.databaseValue) }
    
    
    
    
    
    
    mutating func encode<T>(_ value: T) throws where T: Encodable {
        if let dbValueConvertible = value as? any DatabaseValueConvertible {
            
            
            encode(dbValueConvertible.databaseValue)
        } else {
            try DatabaseValueEncoder(jsonEncoder: jsonEncoder, encode: encode).encode(value)
        }
    }
}

private class DatabaseValueEncoder: Encoder {
    let encode: (DatabaseValue) -> Void
    let jsonEncoder: JSONEncoder
    var requiresJSON = false
    
    init(
        jsonEncoder: JSONEncoder,
        encode: @escaping (DatabaseValue) -> Void
    ) {
        self.jsonEncoder = jsonEncoder
        self.encode = encode
    }
    
    
    
    var codingPath: [any CodingKey] { [] }
    
    
    var userInfo: [CodingUserInfoKey: Any] = [:]
    
    
    
    
    
    
    
    
    func container<Key>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        
        
        
        
        
        requiresJSON = true
        let container = JSONRequiredEncoder.KeyedContainer<Key>(codingPath: codingPath)
        return KeyedEncodingContainer(container)
    }
    
    
    
    
    
    
    
    func unkeyedContainer() -> UnkeyedEncodingContainer {
        
        
        
        
        
        requiresJSON = true
        return JSONRequiredEncoder(codingPath: codingPath)
    }
    
    
    
    
    
    
    
    
    func singleValueContainer() -> SingleValueEncodingContainer {
        DatabaseValueEncodingContainer(encode: encode, jsonEncoder: jsonEncoder)
    }
    
    func encode<T: Encodable>(_ value: T) throws {
        do {
            try value.encode(to: self)
            if requiresJSON {
                
                throw JSONRequiredError()
            }
        } catch is JSONRequiredError {
            let jsonData = try jsonEncoder.encode(value)
            
            
            
            
            
            
            
            let jsonString = String(decoding: jsonData, as: UTF8.self)
            try jsonString.encode(to: self)
        }
    }
}

extension DatabaseValueConvertible where Self: Encodable {
    public var databaseValue: DatabaseValue {
        var dbValue: DatabaseValue! = nil
        try! DatabaseValueEncoder(
            jsonEncoder: Self.databaseJSONEncoder(),
            encode: { dbValue = $0 }
        )
        .encode(self)
        return dbValue
    }
}

extension DatabaseValueConvertible where Self: Encodable & RawRepresentable, Self.RawValue: DatabaseValueConvertible {
    public var databaseValue: DatabaseValue {
        
        return rawValue.databaseValue
    }
}
