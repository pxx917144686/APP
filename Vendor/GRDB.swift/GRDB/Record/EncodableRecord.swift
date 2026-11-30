import Foundation 








































public protocol EncodableRecord: GRDBSendableMetatype {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func encode(to container: inout PersistenceContainer) throws
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    static var databaseEncodingUserInfo: [CodingUserInfoKey: Any] { get }
    
    
    
    
    
    
    static func databaseJSONEncoder(for column: String) -> JSONEncoder
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    static func databaseDataEncodingStrategy(for column: String) -> DatabaseDataEncodingStrategy
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    static func databaseDateEncodingStrategy(for column: String) -> DatabaseDateEncodingStrategy
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    static func databaseUUIDEncodingStrategy(for column: String) -> DatabaseUUIDEncodingStrategy
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy { get }
}

extension EncodableRecord {
    
    
    
    
    public static var databaseEncodingUserInfo: [CodingUserInfoKey: Any] {
        [:]
    }
    
    
    
    
    
    
    
    
    
    
    public static func databaseJSONEncoder(for column: String) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dataEncodingStrategy = .base64
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.nonConformingFloatEncodingStrategy = .throw
        
        encoder.outputFormatting = .sortedKeys
        encoder.userInfo = databaseEncodingUserInfo
        return encoder
    }
    
    
    
    public static func databaseDataEncodingStrategy(for column: String) -> DatabaseDataEncodingStrategy {
        .deferredToData
    }
    
    
    
    public static func databaseDateEncodingStrategy(for column: String) -> DatabaseDateEncodingStrategy {
        .deferredToDate
    }
    
    
    
    public static func databaseUUIDEncodingStrategy(for column: String) -> DatabaseUUIDEncodingStrategy {
        .deferredToUUID
    }
    
    
    
    public static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy {
        .useDefaultKeys
    }
}

extension EncodableRecord {
    
    
    
    
    
    public var databaseDictionary: [String: DatabaseValue] {
        get throws {
            try Dictionary(uniqueKeysWithValues: PersistenceContainer(self))
        }
    }
}

extension EncodableRecord {
    
    
    
    
    
    public func databaseEquals(_ record: Self) -> Bool {
        do {
            return try PersistenceContainer(self).changesIterator(from: PersistenceContainer(record)).next() == nil
        } catch {
            
            return false
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func databaseChanges(from record: some EncodableRecord)
    throws -> [String: DatabaseValue]
    {
        let changes = try PersistenceContainer(self).changesIterator(from: PersistenceContainer(record))
        return Dictionary(uniqueKeysWithValues: changes)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public mutating func databaseChanges(modify: (inout Self) throws -> Void)
    throws -> [String: DatabaseValue]
    {
        let container = try PersistenceContainer(self)
        try modify(&self)
        let changes = try PersistenceContainer(self).changesIterator(from: container)
        return Dictionary(uniqueKeysWithValues: changes)
    }
}







public struct PersistenceContainer: Sendable {
    
    
    private var storage: OrderedDictionary<CaseInsensitiveIdentifier, DatabaseValue>
    
    
    
    
    
    
    public subscript(_ column: String) -> (any DatabaseValueConvertible)? {
        get {
            storage[CaseInsensitiveIdentifier(rawValue: column)]
        }
        set {
            storage.updateValue(
                newValue?.databaseValue ?? .null,
                forKey: CaseInsensitiveIdentifier(rawValue: column))
        }
    }
    
    
    
    
    
    
    public subscript(_ column: some ColumnExpression) -> (any DatabaseValueConvertible)? {
        get { self[column.name] }
        set { self[column.name] = newValue }
    }
    
    init() {
        storage = OrderedDictionary()
    }
    
    init(minimumCapacity: Int) {
        storage = OrderedDictionary(minimumCapacity: minimumCapacity)
    }
    
    
    init<Record: EncodableRecord>(_ record: Record) throws {
        self.init()
        try record.encode(to: &self)
    }
    
    
    @usableFromInline
    init(_ db: Database, _ record: some EncodableRecord & TableRecord) throws {
        let databaseTableName = type(of: record).databaseTableName
        let columnCount = try db.columns(in: databaseTableName).count
        self.init(minimumCapacity: columnCount) 
        try record.encode(to: &self)
    }
    
    
    var columns: [String] { storage.keys.map(\.rawValue) }
    
    
    var values: [DatabaseValue] { storage.values }
    
    
    func databaseValue(at column: String) -> DatabaseValue {
        storage[CaseInsensitiveIdentifier(rawValue: column)] ?? .null
    }
    
    @usableFromInline
    func changesIterator(from container: PersistenceContainer) -> AnyIterator<(String, DatabaseValue)> {
        var newValueIterator = storage.makeIterator()
        return AnyIterator {
            
            while let (column, newDbValue) = newValueIterator.next() {
                let oldDbValue = container.storage[column] ?? .null
                if newDbValue != oldDbValue {
                    return (column.rawValue, oldDbValue)
                }
            }
            return nil
        }
    }
}

extension PersistenceContainer: RandomAccessCollection {
    public typealias Index = Int
    
    public var startIndex: Int { storage.startIndex }
    public var endIndex: Int { storage.endIndex }
    
    
    public subscript(position: Int) -> (String, DatabaseValue) {
        let element = storage[position]
        return (element.key.rawValue, element.value)
    }
}

extension Row {
    convenience init<Record: EncodableRecord>(_ record: Record) throws {
        try self.init(PersistenceContainer(record))
    }
    
    convenience init(_ container: PersistenceContainer) {
        self.init(impl: ArrayRowImpl(columns: container.lazy.map { ($0, $1) }))
    }
}




















public enum DatabaseDataEncodingStrategy: Sendable {
    
    case deferredToData
    
    
    case text
    
    
    case custom(@Sendable (Data) -> (any DatabaseValueConvertible)?)
    
    func encode(_ data: Data) throws -> DatabaseValue {
        switch self {
        case .deferredToData:
            return data.databaseValue
        case .text:
            guard let string = String(data: data, encoding: .utf8) else {
                throw EncodingError.invalidValue(data, EncodingError.Context(
                    codingPath: [],
                    debugDescription: "Non-UTF8 data can't be encoded as text in the database"))
            }
            return string.databaseValue
        case .custom(let format):
            return format(data)?.databaseValue ?? .null
        }
    }
}




















public enum DatabaseDateEncodingStrategy: @unchecked Sendable {
    
    
    
    
    
    
    
    
    
    case deferredToDate
    
    
    
    case timeIntervalSinceReferenceDate
    
    
    
    case timeIntervalSince1970
    
    
    
    case secondsSince1970
    
    
    
    case millisecondsSince1970
    
    
    case iso8601
    
    
    case formatted(DateFormatter)
    
    
    case custom(@Sendable (Date) -> (any DatabaseValueConvertible)?)
    
    
    nonisolated(unsafe) private static let iso8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = .withInternetDateTime
        return formatter
    }()
    
    func encode(_ date: Date) -> DatabaseValue {
        switch self {
        case .deferredToDate:
            return date.databaseValue
        case .timeIntervalSinceReferenceDate:
            return date.timeIntervalSinceReferenceDate.databaseValue
        case .timeIntervalSince1970:
            return date.timeIntervalSince1970.databaseValue
        case .millisecondsSince1970:
            return Int64(floor(1000.0 * date.timeIntervalSince1970)).databaseValue
        case .secondsSince1970:
            return Int64(floor(date.timeIntervalSince1970)).databaseValue
        case .iso8601:
            return Self.iso8601Formatter.string(from: date).databaseValue
        case .formatted(let formatter):
            return formatter.string(from: date).databaseValue
        case .custom(let format):
            return format(date)?.databaseValue ?? .null
        }
    }
}




















public enum DatabaseUUIDEncodingStrategy: Sendable {
    
    
    
    case deferredToUUID
    
    
    case uppercaseString
    
    
    case lowercaseString
    
    func encode(_ uuid: UUID) -> DatabaseValue {
        switch self {
        case .deferredToUUID:
            return uuid.databaseValue
        case .uppercaseString:
            return uuid.uuidString.databaseValue
        case .lowercaseString:
            return uuid.uuidString.lowercased().databaseValue
        }
    }
}


















public enum DatabaseColumnEncodingStrategy: Sendable {
    
    case useDefaultKeys
    
    
    case convertToSnakeCase
    
    
    case custom(@Sendable (any CodingKey) -> String)
    
    func column(forKey key: some CodingKey) -> String {
        switch self {
        case .useDefaultKeys:
            return key.stringValue
        case .convertToSnakeCase:
            return Self._convertToSnakeCase(key.stringValue)
        case let .custom(column):
            return column(key)
        }
    }
    
    
    
    static func _convertToSnakeCase(_ stringKey: String) -> String {
        
        
        
        
        
        
        
        
        
        
        
        guard !stringKey.isEmpty else { return stringKey }

        var words: [Range<String.Index>] = []
        
        
        
        
        
        
        
        
        
        var wordStart = stringKey.startIndex
        var searchRange = stringKey.index(after: wordStart)..<stringKey.endIndex

        
        while let upperCaseRange = stringKey.rangeOfCharacter(
                from: CharacterSet.uppercaseLetters,
                options: [], range: searchRange)
        {
            let untilUpperCase = wordStart..<upperCaseRange.lowerBound
            words.append(untilUpperCase)

            
            searchRange = upperCaseRange.lowerBound..<searchRange.upperBound
            guard let lowerCaseRange = stringKey.rangeOfCharacter(
                    from: CharacterSet.lowercaseLetters,
                    options: [],
                    range: searchRange)
            else {
                
                wordStart = searchRange.lowerBound
                break
            }

            
            
            
            let nextCharacterAfterCapital = stringKey.index(after: upperCaseRange.lowerBound)
            if lowerCaseRange.lowerBound == nextCharacterAfterCapital {
                
                
                
                wordStart = upperCaseRange.lowerBound
            } else {
                
                
                let beforeLowerIndex = stringKey.index(before: lowerCaseRange.lowerBound)
                words.append(upperCaseRange.lowerBound..<beforeLowerIndex)

                
                wordStart = beforeLowerIndex
            }
            searchRange = lowerCaseRange.upperBound..<searchRange.upperBound
        }
        words.append(wordStart..<searchRange.upperBound)
        let result = words
            .map { (range) in stringKey[range].lowercased() }
            .joined(separator: "_")
        return result
    }
}
