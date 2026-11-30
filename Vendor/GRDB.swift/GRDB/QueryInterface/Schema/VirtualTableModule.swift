



















public protocol VirtualTableModule {
    
    
    
    
    
    
    
    
    
    
    associatedtype TableDefinition
    
    
    var moduleName: String { get }
    
    
    
    
    
    
    
    
    
    
    
    func makeTableDefinition(configuration: VirtualTableConfiguration) -> TableDefinition
    
    
    func moduleArguments(for definition: TableDefinition, in db: Database) throws -> [String]
    
    
    
    func database(_ db: Database, didCreate tableName: String, using definition: TableDefinition) throws
}




public struct VirtualTableConfiguration {
    
    
    var ifNotExists: Bool
    
    
    var temporary: Bool
}


public struct VirtualTableOptions: OptionSet, Sendable {
    public let rawValue: Int
    
    public init(rawValue: Int) { self.rawValue = rawValue }
    
    
    public static let ifNotExists = VirtualTableOptions(rawValue: 1 << 0)
    
    
    public static let temporary = VirtualTableOptions(rawValue: 1 << 1)
}

extension Database {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func create(
        virtualTable name: String,
        options: VirtualTableOptions = [],
        using module: String
    ) throws {
        var chunks: [String] = []
        chunks.append("CREATE VIRTUAL TABLE")
        if options.contains(.ifNotExists) {
            chunks.append("IF NOT EXISTS")
        }
        if options.contains(.temporary) {
            chunks.append("temp.\(name.quotedDatabaseIdentifier)")
        } else {
            chunks.append(name.quotedDatabaseIdentifier)
        }
        chunks.append("USING")
        chunks.append(module)
        let sql = chunks.joined(separator: " ")
        try execute(sql: sql)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func create<Module: VirtualTableModule>(
        virtualTable tableName: String,
        options: VirtualTableOptions = [],
        using module: Module,
        _ body: ((Module.TableDefinition) throws -> Void)? = nil)
    throws
    {
        
        let configuration = VirtualTableConfiguration(
            ifNotExists: options.contains(.ifNotExists),
            temporary: options.contains(.temporary))
        let definition = module.makeTableDefinition(configuration: configuration)
        if let body {
            try body(definition)
        }
        
        
        var chunks: [String] = []
        chunks.append("CREATE VIRTUAL TABLE")
        if options.contains(.ifNotExists) {
            chunks.append("IF NOT EXISTS")
        }
        if options.contains(.temporary) {
            chunks.append("temp.\(tableName.quotedDatabaseIdentifier)")
        } else {
            chunks.append(tableName.quotedDatabaseIdentifier)
        }
        chunks.append("USING")
        let arguments = try module.moduleArguments(for: definition, in: self)
        if arguments.isEmpty {
            chunks.append(module.moduleName)
        } else {
            chunks.append(module.moduleName + "(" + arguments.joined(separator: ", ") + ")")
        }
        let sql = chunks.joined(separator: " ")
        
        try inSavepoint {
            try execute(sql: sql)
            try module.database(self, didCreate: tableName, using: definition)
            return .commit
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @_disfavoredOverload
    public func create(virtualTable name: String, ifNotExists: Bool = false, using module: String) throws {
        try create(
            virtualTable: name,
            options: ifNotExists ? .ifNotExists : [],
            using: module)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @_disfavoredOverload
    public func create<Module: VirtualTableModule>(
        virtualTable tableName: String,
        ifNotExists: Bool = false,
        using module: Module,
        _ body: ((Module.TableDefinition) throws -> Void)? = nil)
    throws
    {
        try create(
            virtualTable: tableName,
            options: ifNotExists ? .ifNotExists : [],
            using: module,
            body)
    }
}
