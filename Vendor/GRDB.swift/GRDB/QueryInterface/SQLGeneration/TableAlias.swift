




public class TableAliasBase: @unchecked Sendable {
    
    
    private enum Impl {
        
        
        
        
        case undefined(userName: String?)
        
        
        
        
        
        
        
        
        
        
        
        case table(tableName: String, userName: String?)
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        case proxy(TableAliasBase)
    }
    
    private var impl: Impl
    
    
    private var root: TableAliasBase {
        if case .proxy(let base) = impl {
            return base.root
        } else {
            return self
        }
    }
    
    
    var identityName: String {
        userName ?? tableName
    }
    
    
    var hasUserName: Bool {
        userName != nil
    }
    
    var tableName: String {
        switch impl {
        case .undefined:
            
            fatalError("Undefined alias has no table name")
        case .table(tableName: let tableName, userName: _):
            return tableName
        case .proxy(let base):
            return base.tableName
        }
    }
    
    private var userName: String? {
        switch impl {
        case .undefined(let userName):
            return userName
        case .table(tableName: _, userName: let userName):
            return userName
        case .proxy(let base):
            return base.userName
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    init(name: String? = nil) {
        self.impl = .undefined(userName: name)
    }
    
    init(tableName: String, userName: String? = nil) {
        self.impl = .table(tableName: tableName, userName: userName)
    }
    
    func becomeProxy(of base: TableAliasBase) {
        if self === base {
            return
        }
        
        switch impl {
        case let .undefined(userName):
            if let userName {
                
                assert(base.userName == nil || base.userName == userName)
                base.setUserName(userName)
            }
            self.impl = .proxy(base)
        case let .table(tableName: tableName, userName: userName):
            assert(tableName == base.tableName)
            if let userName {
                
                assert(base.userName == nil || base.userName == userName)
                base.setUserName(userName)
            }
            self.impl = .proxy(base)
        case let .proxy(selfBase):
            selfBase.becomeProxy(of: base)
        }
    }
    
    
    func merged(with other: TableAliasBase) -> TableAliasBase? {
        if self === other {
            return self
        }
        
        let root = self.root
        let otherRoot = other.root
        switch (root.impl, otherRoot.impl) {
        case let (.table(tableName: tableName, userName: userName),
                  .table(tableName: otherTableName, userName: otherUserName)):
            guard tableName == otherTableName else {
                
                return nil
            }
            if let userName, let otherUserName, userName != otherUserName {
                
                return nil
            }
            root.becomeProxy(of: otherRoot)
            return otherRoot
        default:
            
            return nil
        }
    }
    
    private func setUserName(_ userName: String) {
        switch impl {
        case .undefined:
            self.impl = .undefined(userName: userName)
        case .table(tableName: let tableName, userName: _):
            self.impl = .table(tableName: tableName, userName: userName)
        case .proxy(let base):
            base.setUserName(userName)
        }
    }
    
    func setTableName(_ tableName: String) {
        switch impl {
        case .undefined(let userName):
            self.impl = .table(tableName: tableName, userName: userName)
        case .table(tableName: let initialTableName, userName: _):
            
            
            
            
            
            
            
            GRDBPrecondition(
                tableName.lowercased() == initialTableName.lowercased(),
                "A TableAlias most not be used to refer to multiple tables")
        case .proxy(let base):
            base.setTableName(tableName)
        }
    }
}

extension TableAliasBase: Equatable {
    public static func == (lhs: TableAliasBase, rhs: TableAliasBase) -> Bool {
        ObjectIdentifier(lhs.root) == ObjectIdentifier(rhs.root)
    }
}

extension TableAliasBase: Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(root))
    }
}

extension TableAliasBase {
    
    public subscript(_ selectable: some SQLSelectable) -> SQLSelection {
        
        selectable.sqlSelection.qualified(with: self)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public subscript(_ expression: some SQLSpecificExpressible & SQLSelectable & SQLOrderingTerm) -> SQLExpression {
        expression.sqlExpression.qualified(with: self)
    }
    
    public subscript(_ expression: some SQLJSONExpressible &
                     SQLSpecificExpressible &
                     SQLSelectable &
                     SQLOrderingTerm)
    -> AnySQLJSONExpressible
    {
        AnySQLJSONExpressible(sqlExpression: expression.sqlExpression.qualified(with: self))
    }
    
    public subscript(_ ordering: some SQLOrderingTerm) -> SQLOrdering {
        ordering.sqlOrdering.qualified(with: self)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public subscript(_ column: String) -> SQLExpression {
        .qualifiedColumn(column, self)
    }
}














@dynamicMemberLookup
public final class TableAlias<RowDecoder>: TableAliasBase, @unchecked Sendable {
    init(tableName: String, userName: String? = nil)
    where RowDecoder == Void
    {
        super.init(tableName: tableName, userName: userName)
    }
    
    init(root: TableAliasBase) {
        super.init()
        becomeProxy(of: root)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public init(name: String? = nil)
    where RowDecoder == Void
    {
        super.init(name: name)
    }
    
    
    
    
    
    
    
    
    
    
    
    public init(
        name: String? = nil,
        for record: RowDecoder.Type = RowDecoder.self
    ) {
        super.init(name: name)
    }
}

extension TableAlias {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var exists: SQLExpression {
        SQLExpression.qualifiedExists(self)
    }
}

extension TableAlias where RowDecoder: TableRecord {
    public typealias DatabaseComponents = RowDecoder.DatabaseComponents
    
    
    public subscript<T>(
        dynamicMember keyPath: KeyPath<DatabaseComponents, T>
    ) -> SQLSelection
    where T: SQLSelectable
    {
        self[RowDecoder.databaseComponents[keyPath: keyPath]]
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public subscript<T>(
        dynamicMember keyPath: KeyPath<DatabaseComponents, T>
    ) -> SQLExpression
    where T: SQLSpecificExpressible &
    SQLSelectable &
    SQLOrderingTerm
    {
        self[RowDecoder.databaseComponents[keyPath: keyPath]]
    }
    
    public subscript<T>(
        dynamicMember keyPath: KeyPath<DatabaseComponents, T>
    ) -> AnySQLJSONExpressible
    where T: SQLJSONExpressible &
    SQLSpecificExpressible &
    SQLSelectable &
    SQLOrderingTerm
    {
        self[RowDecoder.databaseComponents[keyPath: keyPath]]
    }
    
    public subscript<T>(
        dynamicMember keyPath: KeyPath<DatabaseComponents, T>
    ) -> SQLOrdering
    where T: SQLOrderingTerm {
        self[RowDecoder.databaseComponents[keyPath: keyPath]]
    }
}
