







struct SQLForeignKeyRequest {
    let originTable: String
    let destinationTable: String
    let originColumns: [String]?
    let destinationColumns: [String]?
    
    init(originTable: String, destinationTable: String, foreignKey: ForeignKey?) {
        self.originTable = originTable
        self.destinationTable = destinationTable
        
        self.originColumns = foreignKey?.originColumns
        self.destinationColumns = foreignKey?.destinationColumns
    }
    
    
    func fetchForeignKeyMapping(_ db: Database) throws -> ForeignKeyMapping {
        if let originColumns, let destinationColumns {
            
            GRDBPrecondition(originColumns.count == destinationColumns.count, "Number of columns don't match")
            let mapping = zip(originColumns, destinationColumns).map {
                (origin: $0, destination: $1)
            }
            return mapping
        }
        
        
        
        
        
        
        
        
        guard let originType = try tableType(db, for: originTable) else {
            throw DatabaseError.noSuchTable(originTable)
        }
        
        if originType.isView {
            if originColumns == nil {
                fatalError("""
                    Could not infer foreign key from '\(originTable)' \
                    to '\(destinationTable)'. To fix this error, provide an \
                    explicit `ForeignKey` in the association definition.
                    """)
            }
        } else {
            let foreignKeys = try db.foreignKeys(on: originTable).filter { foreignKey in
                if destinationTable.lowercased() != foreignKey.destinationTable.lowercased() {
                    return false
                }
                if let originColumns {
                    let originColumns = Set(originColumns.lazy.map { $0.lowercased() })
                    let foreignKeyColumns = Set(foreignKey.mapping.lazy.map { $0.origin.lowercased() })
                    if originColumns != foreignKeyColumns {
                        return false
                    }
                }
                if let destinationColumns {
                    
                    let destinationColumns = Set(destinationColumns.lazy.map { $0.lowercased() })
                    let foreignKeyColumns = Set(foreignKey.mapping.lazy.map { $0.destination.lowercased() })
                    if destinationColumns != foreignKeyColumns {
                        return false
                    }
                }
                return true
            }
            
            
            if let foreignKey = foreignKeys.first {
                if foreignKeys.count == 1 {
                    
                    return foreignKey.mapping
                } else {
                    
                    fatalError("""
                    Ambiguous foreign key from '\(originTable)' to \
                    '\(destinationTable)'. To fix this error, provide an \
                    explicit `ForeignKey` in the association definition.
                    """)
                }
            }
        }
        
        
        if let originColumns {
            guard let destinationType = try tableType(db, for: destinationTable) else {
                throw DatabaseError.noSuchTable(destinationTable)
            }
            if destinationType.isView {
                fatalError("""
                    Could not infer foreign key from '\(originTable)' \
                    to '\(destinationTable)'. To fix this error, provide an \
                    explicit `ForeignKey` in the association definition, \
                    with both origin and destination columns.
                    """)
            }
            let destinationColumns = try db.primaryKey(destinationTable).columns
            if originColumns.count == destinationColumns.count {
                let mapping = zip(originColumns, destinationColumns).map {
                    (origin: $0, destination: $1)
                }
                return mapping
            }
        }
        
        fatalError("""
            Could not infer foreign key from '\(originTable)' to \
            '\(destinationTable)'. To fix this error, provide an \
            explicit `ForeignKey` in the association definition.
            """)
    }
    
    private struct TableType {
        var isView: Bool
    }
    
    private func tableType(_ db: Database, for name: String) throws -> TableType? {
        for schemaID in try db.fetchSchemaIdentifiers() {
            if try db.schema(schemaID).containsObjectNamed(name, ofType: .table) {
                return TableType(isView: false)
            }
            if try db.schema(schemaID).containsObjectNamed(name, ofType: .view) {
                return TableType(isView: true)
            }
        }
        
        return nil
    }
}


typealias ForeignKeyMapping = [(origin: String, destination: String)]


typealias JoinMapping = [(left: String, right: String)]

extension ForeignKeyMapping {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func joinMapping(originIsLeft: Bool) -> JoinMapping {
        if originIsLeft {
            return map { (left: $0.origin, right: $0.destination) }
        } else {
            return map { (left: $0.destination, right: $0.origin) }
        }
    }
}
