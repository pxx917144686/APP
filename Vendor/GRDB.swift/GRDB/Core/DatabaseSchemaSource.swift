

























































public protocol DatabaseSchemaSource: Sendable {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func columnsForPrimaryKey(
        _ db: Database,
        inView view: DatabaseObjectID
    ) throws -> [String]?
}

extension DatabaseSchemaSource {
    public func columnsForPrimaryKey(
        _ db: Database,
        inView view: DatabaseObjectID
    ) throws -> [String]? {
        nil
    }
}



extension DatabaseSchemaSource {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func then(_ other: some DatabaseSchemaSource) -> some DatabaseSchemaSource {
        Chained2SchemaSource(first: self, second: other)
    }
}







struct Chained2SchemaSource<Source1, Source2>: DatabaseSchemaSource
where Source1: DatabaseSchemaSource,
      Source2: DatabaseSchemaSource
{
    var first: Source1
    var second: Source2
    
    func columnsForPrimaryKey(_ db: Database, inView view: DatabaseObjectID) throws -> [String]? {
        if let result = try first.columnsForPrimaryKey(db, inView: view) { return result }
        if let result = try second.columnsForPrimaryKey(db, inView: view) { return result }
        return nil
    }
}
