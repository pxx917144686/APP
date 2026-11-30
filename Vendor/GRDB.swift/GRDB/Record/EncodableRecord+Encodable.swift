import Foundation

extension EncodableRecord where Self: Encodable {
    
    
    public func encode(to container: inout PersistenceContainer) throws {
        let encoder = RecordEncoder<Self>(persistenceContainer: container)
        try encode(to: encoder)
        container = encoder.persistenceContainer
    }
}




private class RecordEncoder<Record: EncodableRecord>: Encoder {
    var codingPath: [any CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { Record.databaseEncodingUserInfo }
    private var _persistenceContainer: PersistenceContainer
    var persistenceContainer: PersistenceContainer { _persistenceContainer }
    var keyEncodingStrategy: DatabaseColumnEncodingStrategy { Record.databaseColumnEncodingStrategy }
    
    init(persistenceContainer: PersistenceContainer) {
        _persistenceContainer = persistenceContainer
    }
    
    func container<Key>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        let container = KeyedContainer<Key>(recordEncoder: self)
        return KeyedEncodingContainer(container)
    }
    
    func unkeyedContainer() -> UnkeyedEncodingContainer {
        fatalError("unkeyed encoding is not supported")
    }
    
    func singleValueContainer() -> SingleValueEncodingContainer {
        self
    }
    
    private struct KeyedContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
        var recordEncoder: RecordEncoder
        var userInfo: [CodingUserInfoKey: Any] { Record.databaseEncodingUserInfo }
        var codingPath: [any CodingKey] { [] }
        
        
        func encode(_ value: Bool,   forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: Int,    forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: Int8,   forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: Int16,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: Int32,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: Int64,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: UInt,   forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: UInt8,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: UInt16, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: UInt32, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: UInt64, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: Float,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: Double, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encode(_ value: String, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        
        
        func encode<T>(_ value: T, forKey key: Key) throws where T: Encodable {
            try recordEncoder.encode(value, forKey: key)
        }
        
        func encodeNil(forKey key: Key) throws { recordEncoder.persist(nil, forKey: key) }
        
        
        func encodeIfPresent(_ value: Bool?,   forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: Int?,    forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: Int8?,   forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: Int16?,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: Int32?,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: Int64?,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: UInt?,   forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: UInt8?,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: UInt16?, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: UInt32?, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: UInt64?, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: Float?,  forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: Double?, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        func encodeIfPresent(_ value: String?, forKey key: Key) throws { recordEncoder.persist(value, forKey: key) }
        
        
        func encodeIfPresent<T>(_ value: T?, forKey key: Key) throws where T: Encodable {
            if let value {
                try recordEncoder.encode(value, forKey: key)
            } else {
                recordEncoder.persist(nil, forKey: key)
            }
        }
        
        func nestedContainer<NestedKey>(
            keyedBy keyType: NestedKey.Type,
            forKey key: Key)
        -> KeyedEncodingContainer<NestedKey>
        {
            fatalError("Not implemented")
        }
        
        func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer {
            fatalError("Not implemented")
        }
        
        func superEncoder() -> Encoder {
            recordEncoder
        }
        
        func superEncoder(forKey key: Key) -> Encoder {
            recordEncoder
        }
    }
    
    
    fileprivate func persist(_ value: (any DatabaseValueConvertible)?, forKey key: any CodingKey) {
        _persistenceContainer[keyEncodingStrategy.column(forKey: key)] = value
    }
    
    fileprivate func encode<T>(_ value: T, forKey key: any CodingKey) throws where T: Encodable {
        if let data = value as? Data {
            let column = keyEncodingStrategy.column(forKey: key)
            let dbValue = try Record.databaseDataEncodingStrategy(for: column).encode(data)
            _persistenceContainer[column] = dbValue
        } else if let date = value as? Date {
            let column = keyEncodingStrategy.column(forKey: key)
            let dbValue = Record.databaseDateEncodingStrategy(for: column).encode(date)
            _persistenceContainer[column] = dbValue
        } else if let uuid = value as? UUID {
            let column = keyEncodingStrategy.column(forKey: key)
            let dbValue = Record.databaseUUIDEncodingStrategy(for: column).encode(uuid)
            _persistenceContainer[column] = dbValue
        } else if let value = value as? any DatabaseValueConvertible {
            
            persist(value.databaseValue, forKey: key)
        } else {
            do {
                
                
                
                
                let encoder = ColumnEncoder(recordEncoder: self, key: key)
                try value.encode(to: encoder)
                if encoder.requiresJSON {
                    
                    throw JSONRequiredError()
                }
            } catch is JSONRequiredError {
                
                try autoreleasepool {
                    
                    let jsonData = try Record.databaseJSONEncoder(for: key.stringValue).encode(value)
                    
                    
                    
                    
                    
                    
                    
                    let jsonString = String(decoding: jsonData, as: UTF8.self)
                    persist(jsonString, forKey: key)
                }
            }
        }
    }
}

extension RecordEncoder: SingleValueEncodingContainer {
    private func unsupportedSingleValueEncoding() {
        fatalError("Can't encode a single value in a database row.")
    }
    
    func encodeNil() throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Bool) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: String) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Double) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Float) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Int) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Int8) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Int16) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Int32) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: Int64) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: UInt) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: UInt8) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: UInt16) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: UInt32) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode(_ value: UInt64) throws {
        unsupportedSingleValueEncoding()
    }
    
    func encode<T>(_ value: T) throws where T: Encodable {
        if let record = value as? EncodableRecord {
            try record.encode(to: &_persistenceContainer)
        } else {
            try value.encode(to: self)
        }
    }
}




private class ColumnEncoder<Record: EncodableRecord>: Encoder {
    var recordEncoder: RecordEncoder<Record>
    var key: any CodingKey
    var codingPath: [any CodingKey] { [key] }
    var userInfo: [CodingUserInfoKey: Any] { Record.databaseEncodingUserInfo }
    var requiresJSON = false
    
    init(recordEncoder: RecordEncoder<Record>, key: some CodingKey) {
        self.recordEncoder = recordEncoder
        self.key = key
    }
    
    func container<Key>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> where Key: CodingKey {
        
        
        
        
        
        requiresJSON = true
        let container = JSONRequiredEncoder.KeyedContainer<Key>(codingPath: codingPath)
        return KeyedEncodingContainer(container)
    }
    
    func unkeyedContainer() -> UnkeyedEncodingContainer {
        
        
        
        
        
        requiresJSON = true
        return JSONRequiredEncoder(codingPath: codingPath)
    }
    
    func singleValueContainer() -> SingleValueEncodingContainer { self }
}

extension ColumnEncoder: SingleValueEncodingContainer {
    func encodeNil() throws { recordEncoder.persist(nil, forKey: key) }
    
    func encode(_ value: Bool  ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: Int   ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: Int8  ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: Int16 ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: Int32 ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: Int64 ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: UInt  ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: UInt8 ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: UInt16) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: UInt32) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: UInt64) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: Float ) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: Double) throws { recordEncoder.persist(value, forKey: key) }
    func encode(_ value: String) throws { recordEncoder.persist(value, forKey: key) }
    
    func encode<T>(_ value: T) throws where T: Encodable {
        try recordEncoder.encode(value, forKey: key)
    }
}
