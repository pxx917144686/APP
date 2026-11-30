









































public struct SQLExpression: Sendable {
    private var impl: Impl
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    var preferredJSONInterpretation = JSONInterpretation.deferredToSQLite
    
    
    private enum Impl {
        
        
        
        
        case column(String)
        
        
        
        
        
        case qualifiedColumn(String, TableAliasBase)
        
        
        
        
        
        
        
        
        case databaseValue(DatabaseValue)
        
        
        
        
        case rowValue([SQLExpression])
        
        
        case subquery(SQLSubquery)
        
        
        case literal(SQL)
        
        
        
        
        indirect case cast(SQLExpression, Database.StorageClass)
        
        
        
        
        indirect case between(
                        expression: SQLExpression,
                        lowerBound: SQLExpression,
                        upperBound: SQLExpression,
                        isNegated: Bool)
        
        
        
        
        
        indirect case binary(BinaryOperator, SQLExpression, SQLExpression)
        
        
        
        
        
        indirect case escapableBinary(EscapableBinaryOperator, SQLExpression, SQLExpression, escape: SQLExpression?)
        
        
        
        
        
        
        
        case associativeBinary(AssociativeBinaryOperator, [SQLExpression])
        
        
        
        
        case exists(SQLSubquery, isNegated: Bool)
        
        
        
        
        
        indirect case `in`(SQLExpression, SQLCollection, isNegated: Bool)
        
        
        
        
        indirect case unary(UnaryOperator, SQLExpression)
        
        
        
        
        
        
        
        indirect case compare(EqualityOperator, SQLExpression, SQLExpression)
        
        
        
        
        indirect case tableMatch(TableAliasBase, SQLExpression)
        
        
        
        
        indirect case not(SQLExpression)
        
        
        
        
        indirect case collated(SQLExpression, Database.CollationName)
        
        
        case countAll
        
        
        
        
        
        indirect case simpleFunction(SQLSimpleFunctionInvocation)
        
        
        
        
        
        indirect case aggregateFunction(SQLAggregateFunctionInvocation)

        
        
        
        
        indirect case isEmpty(SQLExpression, isNegated: Bool)
        
        
        
        
        
        
        
        
        
        case fastPrimaryKey
        
        
        
        
        
        
        case qualifiedFastPrimaryKey(TableAliasBase)
        
        
        
        
        
        
        
        case qualifiedExists(TableAliasBase, isNegated: Bool)
        
        
        func qualified(with alias: TableAliasBase) -> Impl {
            switch self {
            case .databaseValue,
                 .qualifiedColumn,
                 .qualifiedFastPrimaryKey,
                 .qualifiedExists,
                 .subquery,
                 .exists:
                return self
                
            case let .column(name):
                return .qualifiedColumn(name, alias)
                
            case let .rowValue(expressions):
                return .rowValue(expressions.map { $0.qualified(with: alias) })
                
            case let .literal(sqlLiteral):
                return .literal(sqlLiteral.qualified(with: alias))
                
            case let .cast(expression, storageClass):
                return .cast(expression.qualified(with: alias), storageClass)
                
            case let .between(
                expression: expression,
                lowerBound: lowerBound,
                upperBound: upperBound,
                isNegated: isNegated):
                
                return .between(
                    expression: expression.qualified(with: alias),
                    lowerBound: lowerBound.qualified(with: alias),
                    upperBound: upperBound.qualified(with: alias),
                    isNegated: isNegated)
                
            case let .binary(op, lhs, rhs):
                return .binary(op, lhs.qualified(with: alias), rhs.qualified(with: alias))
                
            case let .escapableBinary(op, lhs, rhs, escape):
                return .escapableBinary(
                    op,
                    lhs.qualified(with: alias),
                    rhs.qualified(with: alias),
                    escape: escape?.qualified(with: alias))
                
            case let .associativeBinary(op, expressions):
                return .associativeBinary(op, expressions.map { $0.qualified(with: alias) })
                
            case let .in(expression, collection, isNegated: isNegated):
                return .in(
                    expression.qualified(with: alias),
                    collection.qualified(with: alias),
                    isNegated: isNegated
                )
                
            case let .unary(op, expression):
                return .unary(op, expression.qualified(with: alias))
                
            case let .compare(op, lhs, rhs):
                return .compare(op, lhs.qualified(with: alias), rhs.qualified(with: alias))
                
            case let .tableMatch(a, expression):
                return .tableMatch(a, expression.qualified(with: alias))
                
            case let .not(expression):
                return .not(expression.qualified(with: alias))
                
            case let .collated(expression, collationName):
                return .collated(expression.qualified(with: alias), collationName)
                
            case .countAll:
                return .countAll
                
            case let .simpleFunction(invocation):
                return .simpleFunction(invocation.qualified(with: alias))
                
            case let .aggregateFunction(invocation):
                return .aggregateFunction(invocation.qualified(with: alias))
                
            case let .isEmpty(expression, isNegated: isNegated):
                return .isEmpty(expression.qualified(with: alias), isNegated: isNegated)
                
            case .fastPrimaryKey:
                return .qualifiedFastPrimaryKey(alias)
            }
        }
    }
    
    
    
    
    enum BooleanTest {
        
        case `true`
        
        
        case `false`
        
        
        case falsey
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public struct AssociativeBinaryOperator: Hashable, Sendable {
        
        let sql: String
        
        
        let neutralValue: DatabaseValue
        
        
        
        
        
        
        
        let isStrictlyAssociative: Bool
        
        
        
        
        
        
        
        let isBijective: Bool
        
        
        init(sql: String, neutralValue: DatabaseValue, strictlyAssociative: Bool, bijective: Bool) {
            self.sql = sql
            self.neutralValue = neutralValue
            self.isStrictlyAssociative = strictlyAssociative
            self.isBijective = bijective
        }
        
        
        
        
        
        
        
        
        
        public static let add = AssociativeBinaryOperator(
            sql: "+",
            neutralValue: 0.databaseValue,
            strictlyAssociative: false,
            bijective: false)
        
        
        
        
        
        
        
        
        
        public static let multiply = AssociativeBinaryOperator(
            sql: "*",
            neutralValue: 1.databaseValue,
            strictlyAssociative: false,
            bijective: false)
        
        
        
        
        
        
        
        
        
        public static let and = AssociativeBinaryOperator(
            sql: "AND",
            neutralValue: true.databaseValue,
            strictlyAssociative: true,
            bijective: false)
        
        
        
        
        
        
        
        
        
        public static let or = AssociativeBinaryOperator(
            sql: "OR",
            neutralValue: false.databaseValue,
            strictlyAssociative: true,
            bijective: false)
        
        
        
        
        
        
        
        
        
        public static let concat = AssociativeBinaryOperator(
            sql: "||",
            neutralValue: "".databaseValue,
            strictlyAssociative: true,
            bijective: true)
        
        
        
        
        
        
        
        
        
        public static let bitwiseAnd = AssociativeBinaryOperator(
            sql: "&",
            neutralValue: (-1).databaseValue,
            strictlyAssociative: true,
            bijective: false)
        
        
        
        
        
        
        
        
        
        public static let bitwiseOr = AssociativeBinaryOperator(
            sql: "|",
            neutralValue: 0.databaseValue,
            strictlyAssociative: true,
            bijective: false)
    }
    
    
    
    
    
    struct BinaryOperator: Hashable {
        
        let sql: String
        
        
        
        
        
        let isJSONValue: Bool
        
        
        
        
        
        
        
        
        init(_ sql: String, isJSONValue: Bool = false) {
            self.sql = sql
            self.isJSONValue = isJSONValue
        }
        
        
        static let lessThan = BinaryOperator("<")
        
        
        static let lessThanOrEqual = BinaryOperator("<=")
        
        
        static let greaterThan = BinaryOperator(">")
        
        
        static let greaterThanOrEqual = BinaryOperator(">=")
        
        
        static let subtract = BinaryOperator("-")
        
        
        static let divide = BinaryOperator("/")
        
        
        static let match = BinaryOperator("MATCH")
        
        
        static let leftShift = BinaryOperator("<<")
        
        
        static let rightShift = BinaryOperator(">>")
        
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
        
        static let jsonExtractJSON = BinaryOperator("->", isJSONValue: true)
        
        
        static let jsonExtractSQL = BinaryOperator("->>")
#else
        
        @available(iOS 16, macOS 13.2, tvOS 17, watchOS 9, *) 
        static let jsonExtractJSON = BinaryOperator("->", isJSONValue: true)
        
        
        @available(iOS 16, macOS 13.2, tvOS 17, watchOS 9, *) 
        static let jsonExtractSQL = BinaryOperator("->>")
#endif
    }
    
    
    
    
    
    
    struct EscapableBinaryOperator {
        
        let sql: String
        
        
        let negatedSQL: String
        
        
        
        
        init(_ sql: String, negated: String) {
            self.sql = sql
            self.negatedSQL = negated
        }
        
        
        
        
        
        var negated: EscapableBinaryOperator {
            EscapableBinaryOperator(negatedSQL, negated: sql)
        }
        
        
        static let like = EscapableBinaryOperator("LIKE", negated: "NOT LIKE")
    }
    
    
    enum EqualityOperator: String {
        case equal = "="
        case notEqual = "<>"
        case `is` = "IS"
        case isNot = "IS NOT"
        
        var negated: EqualityOperator {
            switch self {
            case .equal: return .notEqual
            case .notEqual: return .equal
            case .is: return .isNot
            case .isNot: return .is
            }
        }
    }
    
    
    struct UnaryOperator: Hashable {
        
        let sql: String
        
        
        init(_ sql: String) {
            self.sql = sql
        }
        
        
        static let minus = UnaryOperator("-")
        
        
        static let bitwiseNot = UnaryOperator("~")
    }
    
    
    
    enum JSONInterpretation {
        
        
        
        
        
        
        
        
        
        
        
        
        case deferredToSQLite
        
        
        
        
        
        
        
        
        
        
        
        case jsonValue
    }
}



extension SQLExpression {    
    
    
    
    
    
    
    static func column(_ name: String) -> Self {
        self.init(impl: .column(name))
    }
    
    
    
    
    
    static func qualifiedColumn(_ name: String, _ alias: TableAliasBase) -> Self {
        self.init(impl: .qualifiedColumn(name, alias))
    }
    
    
    
    
    
    
    
    
    
    
    static func databaseValue(_ dbValue: DatabaseValue) -> Self {
        self.init(impl: .databaseValue(dbValue))
    }
    
    
    static let null = SQLExpression.databaseValue(.null)
    
    
    
    
    static func rowValue(_ expressions: [SQLExpression]) -> Self? {
        guard let expression = expressions.first else {
            return nil
        }
        if expressions.count == 1 {
            return expression
        }
        return self.init(impl: .rowValue(expressions))
    }
    
    
    static func subquery(_ subquery: SQLSubquery) -> Self {
        self.init(impl: .subquery(subquery))
    }
    
    
    static func literal(_ sqlLiteral: SQL) -> Self {
        self.init(impl: .literal(sqlLiteral))
    }
    
    
    
    
    
    
    static func between(
        expression: SQLExpression,
        lowerBound: SQLExpression,
        upperBound: SQLExpression,
        isNegated: Bool = false) -> Self
    {
        if case let .collated(expression, collationName) = expression.impl {
            
            
            
            
            
            
            
            
            
            
            
            
            
            return collated(between(
                                expression: expression,
                                lowerBound: lowerBound,
                                upperBound: upperBound,
                                isNegated: isNegated),
                            collationName)
        } else {
            return self.init(impl: .between(
                                expression: expression,
                                lowerBound: lowerBound,
                                upperBound: upperBound,
                                isNegated: isNegated))
        }
    }
    
    
    
    
    
    
    static func binary(_ op: BinaryOperator, _ lhs: SQLExpression, _ rhs: SQLExpression) -> Self {
        
        
        if case let .collated(lhs, collationName) = lhs.impl {
            
            
            return collated(binary(op, lhs, rhs), collationName)
        } else if case let .collated(rhs, collationName) = rhs.impl {
            
            
            return collated(binary(op, lhs, rhs), collationName)
        } else {
            return self.init(impl: .binary(op, lhs, rhs))
        }
    }
    
    
    
    
    
    static func escapableBinary(
        _ op: EscapableBinaryOperator,
        _ lhs: SQLExpression,
        _ rhs: SQLExpression,
        escape: SQLExpression?)
    -> Self
    {
        self.init(impl: .escapableBinary(op, lhs, rhs, escape: escape))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    static func associativeBinary(_ op: AssociativeBinaryOperator, _ expressions: [SQLExpression]) -> Self {
        
        var expressions = expressions
        if op.isStrictlyAssociative {
            expressions = expressions.flatMap { expression -> [SQLExpression] in
                if case .associativeBinary(op, let expressions) = expression.impl {
                    return expressions
                } else {
                    return [expression]
                }
            }
        }
        
        guard let expression = expressions.first else {
            return op.neutralValue.sqlExpression
        }
        if expressions.count == 1 {
            return expression
        }
        return self.init(impl: .associativeBinary(op, expressions))
    }
    
    
    
    
    static func exists(_ subquery: SQLSubquery) -> Self {
        self.init(impl: .exists(subquery, isNegated: false))
    }
    
    
    
    
    
    
    
    static func `in`(_ expression: SQLExpression, _ collection: SQLCollection, isNegated: Bool = false) -> Self {
        self.init(impl: .in(expression, collection, isNegated: isNegated))
    }
    
    
    
    
    static func unary(_ op: UnaryOperator, _ expression: SQLExpression) -> Self {
        self.init(impl: .unary(op, expression))
    }
    
    
    
    
    
    
    
    
    
    static func compare(_ op: EqualityOperator, _ lhs: SQLExpression, _ rhs: SQLExpression) -> Self {
        
        
        if case let .collated(lhs, collationName) = lhs.impl {
            
            
            return collated(compare(op, lhs, rhs), collationName)
        } else if case let .collated(rhs, collationName) = rhs.impl {
            
            
            return collated(compare(op, lhs, rhs), collationName)
        } else {
            return self.init(impl: .compare(op, lhs, rhs))
        }
    }
    
    
    
    
    
    
    static func equal(_ lhs: SQLExpression, _ rhs: SQLExpression) -> Self {
        switch (lhs.impl, rhs.impl) {
        case let (impl, .databaseValue(.null)),
             let (.databaseValue(.null), impl):
            
            return compare(.is, SQLExpression(impl: impl), .null)
        default:
            
            return compare(.equal, lhs, rhs)
        }
    }
    
    
    
    
    static func tableMatch(_ alias: TableAliasBase, _ expression: SQLExpression) -> Self {
        self.init(impl: .tableMatch(alias, expression))
    }
    
    
    
    
    static func not(_ expression: SQLExpression) -> Self {
        self.init(impl: .not(expression))
    }
    
    
    
    
    static func collated(_ expression: SQLExpression, _ collationName: Database.CollationName) -> Self {
        switch expression.impl {
        case let .in(expression, collection, isNegated: isNegated):
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            return .in(.collated(expression, collationName), collection, isNegated: isNegated)
            
        case let .associativeBinary(op, expressions):
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            return .associativeBinary(op, expressions.map { $0.collating(collationName) })
            
        default:
            return self.init(impl: .collated(expression, collationName))
        }
    }
    
    
    
    
    
    
    
    private static let knownPureFunctions: Set<String> = [
        "ABS",
        "CHAR",
        "COALESCE",
        "GLOB",
        "HEX",
        "IFNULL",
        "IIF",
        "INSTR",
        "JSON",
        "JSON_ARRAY",
        "JSON_GROUP_ARRAY",
        "JSON_GROUP_OBJECT",
        "JSON_INSERT",
        "JSON_OBJECT",
        "JSON_PATCH",
        "JSON_REMOVE",
        "JSON_REPLACE",
        "JSON_SET",
        "JSON_QUOTE",
        "JSONB",
        "JSONB_ARRAY",
        "JSONB_EXTRACT",
        "JSONB_GROUP_ARRAY",
        "JSONB_GROUP_OBJECT",
        "JSONB_INSERT",
        "JSONB_OBJECT",
        "JSONB_PATCH",
        "JSONB_REMOVE",
        "JSONB_REPLACE",
        "JSONB_SET",
        "LENGTH",
        "LIKE",
        "LIKELIHOOD",
        "LIKELY",
        "LOAD_EXTENSION",
        "LOWER",
        "LTRIM",
        "NULLIF",
        "PRINTF",
        "QUOTE",
        "REPLACE",
        "ROUND",
        "RTRIM",
        "SOUNDEX",
        "SQLITE_COMPILEOPTION_GET",
        "SQLITE_COMPILEOPTION_USED",
        "SQLITE_SOURCE_ID",
        "SQLITE_VERSION",
        "SUBSTR",
        "TRIM",
        "TYPEOF",
        "UNICODE",
        "UNLIKELY",
        "UPPER",
        "ZEROBLOB",
    ]
    
    private static let knownAggregateFunctions: Set<String> = [
        "AVG",
        "COUNT",
        "GROUP_CONCAT",
        "JSON_GROUP_ARRAY",
        "JSON_GROUP_OBJECT",
        "MAX", 
        "MIN", 
        "SUM",
        "TOTAL",
    ]
    
    private static let knownFunctionsReturningJSONValue: Set<String> = [
        "JSON",
        "JSON_ARRAY",
        "JSON_GROUP_ARRAY",
        "JSON_GROUP_OBJECT",
        "JSON_INSERT",
        "JSON_OBJECT",
        "JSON_PATCH",
        "JSON_REMOVE",
        "JSON_REPLACE",
        "JSON_SET",
        "JSON_QUOTE",
        "JSONB",
        "JSONB_ARRAY",
        "JSONB_GROUP_ARRAY",
        "JSONB_GROUP_OBJECT",
        "JSONB_INSERT",
        "JSONB_OBJECT",
        "JSONB_PATCH",
        "JSONB_REMOVE",
        "JSONB_REPLACE",
        "JSONB_SET",
    ]
    
    
    static let countAll = SQLExpression(impl: .countAll)
    
    
    static func function(_ functionName: String, _ arguments: [SQLExpression]) -> Self {
        let name = functionName.uppercased()
        
        if (name == "MAX" || name == "MIN") && arguments.count > 1 {
            return .simpleFunction(
                functionName,
                arguments,
                isPure: true,
                isJSONValue: false)
            
        } else if Self.knownAggregateFunctions.contains(name) {
            return .aggregateFunction(
                functionName,
                arguments,
                isJSONValue: Self.knownFunctionsReturningJSONValue.contains(name))
            
        } else {
            let isJSONValue: Bool
            if name == "JSON_EXTRACT" && arguments.count > 2 {
                isJSONValue = true
            } else {
                isJSONValue = Self.knownFunctionsReturningJSONValue.contains(name)
            }
            
            return .simpleFunction(
                functionName, arguments,
                isPure: Self.knownPureFunctions.contains(name),
                isJSONValue: isJSONValue)
        }
    }
    
    
    
    
    static func simpleFunction(
        _ name: String,
        _ arguments: [SQLExpression],
        isPure: Bool = false,
        isJSONValue: Bool = false)
    -> Self
    {
        .init(impl: .simpleFunction(SQLSimpleFunctionInvocation(
            name: name,
            arguments: arguments,
            isPure: isPure,
            isJSONValue: isJSONValue)))
    }
    
    
    static func aggregateFunction(
        _ name: String,
        _ arguments: [SQLExpression],
        isDistinct: Bool = false,
        ordering: SQLOrdering? = nil,
        filter: SQLExpression? = nil,
        isJSONValue: Bool = false)
    -> Self
    {
        .init(impl: .aggregateFunction(.init(
            name: name,
            arguments: arguments,
            isDistinct: isDistinct,
            ordering: ordering,
            filter: filter,
            isJSONValue: isJSONValue)))
    }
    
    
    
    
    static func count(_ expression: SQLExpression) -> Self {
        function("COUNT", [expression])
    }
    
    
    
    
    static func countDistinct(_ expression: SQLExpression) -> Self {
        aggregateFunction("COUNT", [expression], isDistinct: true)
    }
    
    
    
    
    
    static func isEmpty(_ expression: SQLExpression, isNegated: Bool = false) -> Self {
        self.init(impl: .isEmpty(expression, isNegated: isNegated))
    }
    
    
    
    
    static func cast(_ expression: SQLExpression, as storageClass: Database.StorageClass) -> Self {
        self.init(impl: .cast(expression, storageClass))
    }
    
    
    
    
    
    
    
    
    
    
    
    static let fastPrimaryKey = SQLExpression(impl: .fastPrimaryKey)
    
    
    
    
    
    
    
    
    
    static func qualifiedFastPrimaryKey(_ alias: TableAliasBase) -> Self {
        self.init(impl: .qualifiedFastPrimaryKey(alias))
    }
    
    
    
    
    
    
    
    static func qualifiedExists(_ alias: TableAliasBase) -> Self {
        self.init(impl: .qualifiedExists(alias, isNegated: false))
    }
}



extension SQLExpression {
    
    func qualified(with alias: TableAliasBase) -> Self {
        .init(impl: impl.qualified(with: alias), preferredJSONInterpretation: preferredJSONInterpretation)
    }
    
    func withPreferredJSONInterpretation(_ interpretation: JSONInterpretation) -> Self {
        .init(impl: impl, preferredJSONInterpretation: interpretation)
    }
}



extension SQLExpression {
    
    
    
    func quotedSQL(_ db: Database) throws -> String {
        let context = SQLGenerationContext(db, argumentsSink: .literalValues)
        return try sql(context)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func column(_ db: Database, for alias: TableAliasBase, acceptsBijection: Bool = false) throws -> String? {
        switch impl {
        case let .qualifiedColumn(name, a):
            if alias == a {
                return name
            } else {
                return nil
            }
            
        case let .associativeBinary(op, expressions):
            assert(expressions.count > 1)
            guard acceptsBijection && op.isBijective else {
                return nil
            }
            let nonConstants = expressions.filter { $0.isConstantInRequest == false }
            if nonConstants.count == 1 {
                return try nonConstants[0].column(db, for: alias, acceptsBijection: acceptsBijection)
            }
            return nil
            
        case let .unary(op, expression):
            if acceptsBijection && op == .minus {
                return try expression.column(db, for: alias, acceptsBijection: acceptsBijection)
            }
            return nil
            
        case let .collated(expression, _):
            return try expression.column(db, for: alias, acceptsBijection: acceptsBijection)
            
        case let .simpleFunction(invocation) where acceptsBijection:
            return try invocation.column(db, for: alias)
            
        case let .qualifiedFastPrimaryKey(a):
            if alias == a {
                return try db.primaryKey(alias.tableName).fastPrimaryKeyColumn
            }
            return nil
            
        default:
            return nil
        }
    }
    
    
    
    
    
    
    
    func sql(_ context: SQLGenerationContext, wrappedInParenthesis: Bool = false) throws -> String {
        switch impl {
        case let .column(name):
            return name.quotedDatabaseIdentifier
            
        case let .qualifiedColumn(name, alias):
            if let qualifier = context.qualifier(for: alias) {
                return qualifier.quotedDatabaseIdentifier
                    + "."
                    + name.quotedDatabaseIdentifier
            }
            return name.quotedDatabaseIdentifier
            
        case let .databaseValue(dbValue):
            if dbValue.isNull {
                
                return "NULL"
            } else if context.append(arguments: [dbValue]) {
                
                return "?"
            } else {
                
                return try String.fetchOne(context.db, sql: "SELECT QUOTE(?)", arguments: [dbValue])!
            }
            
        case let .rowValue(expressions):
            assert(!expressions.isEmpty)
            let values = try expressions.map { try $0.sql(context) }
            return "("
                + values.joined(separator: ", ")
                + ")"
            
        case let .subquery(subquery):
            return try "("
                + subquery.sql(context)
                + ")"
            
        case let .literal(sqlLiteral):
            var resultSQL = try sqlLiteral.sql(context)
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .cast(expression, storageClass):
            return try "CAST(\(expression.sql(context, wrappedInParenthesis: false)) AS \(storageClass.rawValue))"
            
        case let .between(expression: expression, lowerBound: lowerBound, upperBound: upperBound, isNegated: isNegated):
            var resultSQL = try """
                \(expression.sql(context, wrappedInParenthesis: true)) \
                \(isNegated ? "NOT BETWEEN" : "BETWEEN") \
                \(lowerBound.sql(context, wrappedInParenthesis: true)) \
                AND \
                \(upperBound.sql(context, wrappedInParenthesis: true))
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .binary(op, lhs, rhs):
            var resultSQL = try """
                \(lhs.sql(context, wrappedInParenthesis: true)) \
                \(op.sql) \
                \(rhs.sql(context, wrappedInParenthesis: true))
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .escapableBinary(op, lhs, rhs, escape):
            var resultSQL = try """
                \(lhs.sql(context, wrappedInParenthesis: true)) \
                \(op.sql) \
                \(rhs.sql(context, wrappedInParenthesis: true))
                """
            if let escape {
                resultSQL += try " ESCAPE \(escape.sql(context, wrappedInParenthesis: true))"
            }
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .associativeBinary(op, expressions):
            assert(expressions.count > 1)
            let expressionSQLs = try expressions.map {
                try $0.sql(context, wrappedInParenthesis: true)
            }
            let joiner = " \(op.sql) "
            var resultSQL = expressionSQLs.joined(separator: joiner)
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .exists(subquery, isNegated: isNegated):
            var resultSQL = try """
                \(isNegated ? "NOT EXISTS" : "EXISTS") \
                (\(subquery.sql(context)))
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .in(expression, collection, isNegated: isNegated):
            var resultSQL = try """
                \(expression.sql(context, wrappedInParenthesis: true)) \
                \(isNegated ? "NOT IN" : "IN") \
                \(collection.sql(context))
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .unary(op, expression):
            var resultSQL = try op.sql + expression.sql(context, wrappedInParenthesis: true)
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .compare(op, lhs, rhs):
            var resultSQL = try """
                \(lhs.sql(context, wrappedInParenthesis: true)) \
                \(op.rawValue) \
                \(rhs.sql(context, wrappedInParenthesis: true))
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .tableMatch(alias, expression):
            var resultSQL = try """
                \(context.resolvedName(for: alias).quotedDatabaseIdentifier) \
                MATCH \
                \(expression.sql(context, wrappedInParenthesis: true))
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .not(expression):
            var resultSQL = try "NOT \(expression.sql(context, wrappedInParenthesis: true))"
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case let .collated(expression, collationName):
            var resultSQL = try """
                \(expression.sql(context)) \
                COLLATE \
                \(collationName.rawValue)
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case .countAll:
            return "COUNT(*)"
            
        case let .simpleFunction(invocation):
            return try invocation.sql(context)
            
        case let .aggregateFunction(invocation):
            return try invocation.sql(context, wrappedInParenthesis: wrappedInParenthesis)
            
        case let .isEmpty(expression, isNegated: isNegated):
            var resultSQL = try """
                \(expression.sql(context, wrappedInParenthesis: true)) \
                \(isNegated ? "> 0" : "= 0")
                """
            if wrappedInParenthesis {
                resultSQL = "(\(resultSQL))"
            }
            return resultSQL
            
        case .fastPrimaryKey:
            
            
            fatalError("SQLExpression.fastPrimaryKey is not qualified.")
            
        case let .qualifiedFastPrimaryKey(alias):
            let primaryKey = try context.db.primaryKey(alias.tableName)
            guard let column = primaryKey.fastPrimaryKeyColumn else {
                fatalError("Not implemented for WITHOUT ROWID table with a multi-columns primary key")
            }
            return try SQLExpression
                .qualifiedColumn(column, alias)
                .sql(context, wrappedInParenthesis: wrappedInParenthesis)
            
        case let .qualifiedExists(alias, isNegated: isNegated):
            
            
            let existenceCheckColumns = try context.db.existenceCheckColumns(in: alias.tableName)
            if isNegated {
                return try existenceCheckColumns
                    .map { SQLExpression.qualifiedColumn($0, alias) == nil }
                    .joined(operator: .and)
                    .sql(context, wrappedInParenthesis: wrappedInParenthesis)
            } else {
                return try existenceCheckColumns
                    .map { SQLExpression.qualifiedColumn($0, alias) != nil }
                    .joined(operator: .or)
                    .sql(context, wrappedInParenthesis: wrappedInParenthesis)
            }
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func identifyingColums(_ db: Database, for alias: TableAliasBase) throws -> Set<String> {
        switch impl {
        case let .rowValue(expressions):
            assert(!expressions.isEmpty)
            return try expressions.reduce(into: []) { try $0.formUnion($1.identifyingColums(db, for: alias)) }
            
        case let .associativeBinary(op, expressions):
            assert(expressions.count > 1)
            if op == .and {
                return try expressions.reduce(into: []) { try $0.formUnion($1.identifyingColums(db, for: alias)) }
            } else if op == .or {
                return []
            } else {
                return []
            }
            
        case let .compare(op, lhs, rhs):
            switch op {
            case .equal, .is:
                if let column = try lhs.column(db, for: alias, acceptsBijection: true),
                   rhs.isConstantInRequest
                {
                    return [column]
                }
                
                if let column = try rhs.column(db, for: alias, acceptsBijection: true),
                   lhs.isConstantInRequest
                {
                    return [column]
                }
                
                return []
                
            case .notEqual, .isNot:
                return []
            }
            
        case let .collated(expression, _):
            return try expression.identifyingColums(db, for: alias)
            
        default:
            return []
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func identifyingRowIDs(_ db: Database, for alias: TableAliasBase) throws -> Set<Int64>? {
        switch impl {
        case let .databaseValue(dbValue):
            if dbValue.isNull || dbValue == false.databaseValue {
                
                
                
                return []
            }
            return nil
            
        case let .associativeBinary(op, expressions):
            assert(expressions.count > 1)
            if op == .and {
                var result: Set<Int64>?
                for expression in expressions {
                    if let expressionRowIDs = try expression.identifyingRowIDs(db, for: alias) {
                        if var rowIDs = result {
                            rowIDs.formIntersection(expressionRowIDs)
                            result = rowIDs
                            if rowIDs.isEmpty {
                                break
                            }
                        } else {
                            result = expressionRowIDs
                        }
                    }
                }
                return result
            } else if op == .or {
                var result: Set<Int64> = []
                for expression in expressions {
                    if let expressionRowIDs = try expression.identifyingRowIDs(db, for: alias) {
                        result.formUnion(expressionRowIDs)
                    } else {
                        return nil
                    }
                }
                return result
            } else {
                return nil
            }
            
        case let .in(expression, collection, isNegated: false):
            if let expressions = collection.collectionExpressions,
               let column = try expression.column(db, for: alias),
               try db.columnIsRowID(column, of: alias.tableName)
            {
                return Set(expressions.compactMap { expression in
                    if case let .databaseValue(dbValue) = expression.impl {
                        return Int64.fromDatabaseValue(dbValue)
                    } else {
                        return nil
                    }
                })
            } else {
                return nil
            }
            
        case let .compare(op, lhs, rhs):
            switch op {
            case .equal, .is:
                if let column = try lhs.column(db, for: alias),
                   try db.columnIsRowID(column, of: alias.tableName),
                   case .databaseValue(let dbValue) = rhs.impl
                {
                    if let rowID = Int64.fromDatabaseValue(dbValue) {
                        return [rowID]
                    } else {
                        
                        return []
                    }
                }
                
                if let column = try rhs.column(db, for: alias),
                   try db.columnIsRowID(column, of: alias.tableName),
                   case .databaseValue(let dbValue) = lhs.impl
                {
                    if let rowID = Int64.fromDatabaseValue(dbValue) {
                        return [rowID]
                    } else {
                        
                        return []
                    }
                }
                
                return nil
                
            case .notEqual, .isNot:
                return nil
            }
            
        case let .collated(expression, _):
            return try expression.identifyingRowIDs(db, for: alias)
            
        default:
            return nil
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func `is`(_ test: BooleanTest) -> SQLExpression {
        switch impl {
        case let .databaseValue(dbValue):
            switch dbValue.storage {
            case .null:
                return .null
                
            case .int64(let int64) where int64 == 0 || int64 == 1:
                switch test {
                case .true:
                    return (int64 == 1).sqlExpression
                case .false, .falsey:
                    return (int64 == 0).sqlExpression
                }
                
            default:
                switch test {
                case .true:
                    return .compare(.equal, self, true.sqlExpression)
                case .false:
                    return .compare(.equal, self, false.sqlExpression)
                case .falsey:
                    return .not(self)
                }
            }
            
        case let .between(expression: expression, lowerBound: lowerBound, upperBound: upperBound, isNegated: isNegated):
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                return .between(
                    expression: expression,
                    lowerBound: lowerBound,
                    upperBound: upperBound,
                    isNegated: !isNegated)
            }
            
        case let .escapableBinary(op, lhs, rhs, escape):
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                return .escapableBinary(op.negated, lhs, rhs, escape: escape)
            }
            
        case let .exists(subquery, isNegated: isNegated):
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                return SQLExpression(impl: .exists(subquery, isNegated: !isNegated))
            }
            
        case let .in(expression, collection, isNegated: isNegated):
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                return .in(expression, collection, isNegated: !isNegated)
            }
            
        case let .compare(op, lhs, rhs):
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                return .compare(op.negated, lhs, rhs)
            }
            
        case .not:
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                
                return .not(self)
            }
            
        case let .collated(expression, collationName):
            return .collated(expression.is(test), collationName)
            
        case let .isEmpty(expression, isNegated: isNegated):
            switch test {
            case .true:
                return self
            case .false, .falsey:
                return .isEmpty(expression, isNegated: !isNegated)
            }
            
        case let .qualifiedExists(alias, isNegated: isNegated):
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                return SQLExpression(impl: .qualifiedExists(alias, isNegated: !isNegated))
            }
            
        default:
            switch test {
            case .true:
                return .compare(.equal, self, true.sqlExpression)
                
            case .false:
                return .compare(.equal, self, false.sqlExpression)
                
            case .falsey:
                return .not(self)
            }
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    var isConstantInRequest: Bool {
        switch impl {
        case .databaseValue:
            return true
            
        case let .rowValue(expressions),
             let .associativeBinary(_, expressions):
            return expressions.allSatisfy(\.isConstantInRequest)
            
        case let .cast(expression, _):
            return expression.isConstantInRequest
            
        case let .between(expression: expression, lowerBound: lowerBound, upperBound: upperBound, isNegated: _):
            return expression.isConstantInRequest
                && lowerBound.isConstantInRequest
                && upperBound.isConstantInRequest
            
        case let .binary(_, lhs, rhs),
             let .compare(_, lhs, rhs):
            return lhs.isConstantInRequest && rhs.isConstantInRequest
            
        case let .in(expression, collection, isNegated: _):
            guard let expressions = collection.collectionExpressions else {
                return false
            }
            return expression.isConstantInRequest && expressions.allSatisfy(\.isConstantInRequest)
            
        case let .unary(_, expression),
             let .not(expression),
             let .isEmpty(expression, isNegated: _),
             let .collated(expression, _):
            return expression.isConstantInRequest
            
        case let .simpleFunction(invocation):
            return invocation.isConstantInRequest
            
        default:
            return false
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    var isAggregate: Bool {
        switch impl {
        case let .rowValue(expressions),
             let .associativeBinary(_, expressions):
            return expressions.contains(where: \.isAggregate)
            
        case let .between(expression: expression, lowerBound: _, upperBound: _, isNegated: _),
             let .unary(_, expression),
             let .not(expression),
             let .collated(expression, _),
             let .isEmpty(expression, isNegated: _):
            return expression.isAggregate
            
        case let .binary(_, lhs, rhs),
             let .compare(_, lhs, rhs):
            return lhs.isAggregate || rhs.isAggregate
            
        case let .in(expression, collection, isNegated: _):
            if expression.isAggregate {
                
                return true
            }
            
            if let expressions = collection.collectionExpressions,
               expressions.contains(where: \.isAggregate)
            {
                
                return true
            }
            
            return false
            
        case .countAll:
            return true
            
        case .aggregateFunction:
            return true
            
        default:
            return false
        }
    }
}


struct SQLSimpleFunctionInvocation {
    var name: String
    var arguments: [SQLExpression]
    
    
    
    
    var isPure: Bool
    
    
    
    
    
    var isJSONValue: Bool

    var isConstantInRequest: Bool {
        isPure && arguments.allSatisfy(\.isConstantInRequest)
    }
    
    func qualified(with alias: TableAliasBase) -> Self {
        SQLSimpleFunctionInvocation(
            name: name,
            arguments: arguments.map { $0.qualified(with: alias) },
            isPure: isPure,
            isJSONValue: isJSONValue)
    }
    
    func column(_ db: Database, for alias: TableAliasBase) throws -> String? {
        let name = name.uppercased()
        if ["HEX", "QUOTE"].contains(name) && arguments.count == 1 {
            return try arguments[0].column(db, for: alias, acceptsBijection: true)
        } else if name == "IFNULL" && arguments.count == 2 && arguments[1].isConstantInRequest {
            return try arguments[0].column(db, for: alias, acceptsBijection: true)
        } else {
            return nil
        }
    }
    
    func sql(_ context: SQLGenerationContext) throws -> String {
        var sql = name
        sql += "("
        sql += try arguments
            .map { try $0.sql(context) }
            .joined(separator: ", ")
        sql += ")"
        return sql
    }
}


struct SQLAggregateFunctionInvocation {
    var name: String
    var arguments: [SQLExpression]
    var isDistinct = false
    var ordering: SQLOrdering? 
    var filter: SQLExpression? 
    
    
    
    
    
    var isJSONValue: Bool
    
    func qualified(with alias: TableAliasBase) -> Self {
        SQLAggregateFunctionInvocation(
            name: name,
            arguments: arguments.map { $0.qualified(with: alias) },
            isDistinct: isDistinct,
            ordering: ordering?.qualified(with: alias),
            filter: filter?.qualified(with: alias),
            isJSONValue: isJSONValue)
    }
    
    func sql(_ context: SQLGenerationContext, wrappedInParenthesis: Bool) throws -> String {
        var sql = name
        
        if isDistinct {
            sql += "(DISTINCT "
        } else {
            sql += "("
        }
        
        sql += try arguments
            .map { try $0.sql(context) }
            .joined(separator: ", ")
        
        if let ordering {
            sql += try " ORDER BY \(ordering.sql(context))"
        }
        
        sql += ")"
        
        if let filter {
            sql += try " FILTER (WHERE \(filter.sql(context)))"
        }
        
        if wrappedInParenthesis && filter != nil {
            return "(\(sql))"
        } else {
            return sql
        }
    }
}



extension SQLExpression {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    var isJSONValue: Bool {
        switch impl {
        case .databaseValue(.null):
            return true
            
        case let .binary(op, _, _):
            return op.isJSONValue
            
        case let .collated(expression, _):
            return expression.isJSONValue
            
        case let .simpleFunction(invocation):
            return invocation.isJSONValue
            
        case let .aggregateFunction(invocation):
            return invocation.isJSONValue
            
        default:
            return false
        }
    }
    
#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
    
    var jsonBuilderExpression: SQLExpression {
        switch preferredJSONInterpretation {
        case .deferredToSQLite:
            return self
            
        case .jsonValue:
            if isJSONValue {
                return self
            } else if Database.sqliteLibVersionNumber >= 3045000 {
                return .function("JSONB", [self])
            } else {
                return .function("JSON", [self])
            }
        }
    }
#else
    @available(iOS 16, tvOS 17, watchOS 9, *) 
    
    var jsonBuilderExpression: SQLExpression {
        switch preferredJSONInterpretation {
        case .deferredToSQLite:
            return self
            
        case .jsonValue:
            if isJSONValue {
                return self
            } else if Database.sqliteLibVersionNumber >= 3045000 {
                return .function("JSONB", [self])
            } else {
                return .function("JSON", [self])
            }
        }
    }
#endif
}






public protocol SQLExpressible {
    
    var sqlExpression: SQLExpression { get }
}

extension SQLExpressible where Self == Column {
    
    
    
    
    
    
    
    
    public static var rowID: Self { Column.rowID }
}




































































public protocol SQLSpecificExpressible: SQLExpressible, SQLSelectable, SQLOrderingTerm {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
}

extension SQLSpecificExpressible {
    public var sqlSelection: SQLSelection {
        .expression(sqlExpression)
    }
    
    public var sqlOrdering: SQLOrdering {
        .expression(sqlExpression)
    }
}

extension SQLExpression: SQLSpecificExpressible {
    
    @available(*, deprecated, message: "Already SQLExpression")
    public var sqlExpression: SQLExpression { self }
}

extension Sequence where Element: SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func joined(operator: SQLExpression.AssociativeBinaryOperator) -> SQLExpression {
        .associativeBinary(`operator`, map(\.sqlExpression))
    }
}

extension Sequence where Element == any SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func joined(operator: SQLExpression.AssociativeBinaryOperator) -> SQLExpression {
        .associativeBinary(`operator`, map(\.sqlExpression))
    }
}



extension SQLSpecificExpressible {
    
    
    public var asc: SQLOrdering {
        .asc(sqlExpression)
    }
    
    
    public var desc: SQLOrdering {
        .desc(sqlExpression)
    }
    
    #if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC
    
    public var ascNullsLast: SQLOrdering {
        .ascNullsLast(sqlExpression)
    }
    
    
    public var descNullsFirst: SQLOrdering {
        .descNullsFirst(sqlExpression)
    }
    #else
    
    @available(iOS 14, macOS 10.16, tvOS 14, *) 
    public var ascNullsLast: SQLOrdering {
        .ascNullsLast(sqlExpression)
    }
    
    
    @available(iOS 14, macOS 10.16, tvOS 14, *) 
    public var descNullsFirst: SQLOrdering {
        .descNullsFirst(sqlExpression)
    }
    #endif
}



extension SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func forKey(_ key: String) -> SQLSelection {
        .aliasedExpression(sqlExpression, key)
    }
    
    
    
    
    public func forKey(_ key: some CodingKey) -> SQLSelection {
        forKey(key.stringValue)
    }
}



extension SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func collating(_ collation: Database.CollationName) -> SQLExpression {
        .collated(sqlExpression, collation)
    }
    
    
    
    
    
    
    
    
    public func collating(_ collation: DatabaseCollation) -> SQLExpression {
        .collated(sqlExpression, Database.CollationName(rawValue: collation.name))
    }
}
