







public func abs(_ value: some SQLSpecificExpressible) -> SQLExpression {
    .function("ABS", [value.sqlExpression])
}

#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC








public func average(
    _ value: some SQLSpecificExpressible,
    filter: (any SQLSpecificExpressible)? = nil)
-> SQLExpression {
    .aggregateFunction("AVG", [value.sqlExpression], filter: filter?.sqlExpression)
}
#else








@available(iOS 14, macOS 10.16, tvOS 14, *) 
public func average(
    _ value: some SQLSpecificExpressible,
    filter: some SQLSpecificExpressible)
-> SQLExpression {
    .aggregateFunction(
        "AVG", [value.sqlExpression],
        filter: filter.sqlExpression)
}









public func average(_ value: some SQLSpecificExpressible) -> SQLExpression {
    .aggregateFunction("AVG", [value.sqlExpression])
}
#endif











public func cast(_ expression: some SQLSpecificExpressible, as storageClass: Database.StorageClass) -> SQLExpression {
    .cast(expression.sqlExpression, as: storageClass)
}














public func coalesce(_ values: some Collection<any SQLSpecificExpressible>) -> SQLExpression {
    
    
    guard let value = values.first else {
        return .null
    }
    if values.count > 1 {
        return .function("COALESCE", values.map { $0.sqlExpression })
    } else {
        return value.sqlExpression
    }
}









public func count(_ counted: some SQLSpecificExpressible) -> SQLExpression {
    .count(counted.sqlExpression)
}









public func count(distinct value: some SQLSpecificExpressible) -> SQLExpression {
    .countDistinct(value.sqlExpression)
}

extension SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    public static func ?? (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .function("IFNULL", [lhs.sqlExpression, rhs.sqlExpression])
    }
}









public func length(_ value: some SQLSpecificExpressible) -> SQLExpression {
    .function("LENGTH", [value.sqlExpression])
}









public func max(
    _ value1: any SQLSpecificExpressible,
    _ value2: any SQLExpressible,
    _ values: any SQLExpressible...
) -> SQLExpression {
    .simpleFunction("MAX", [value1.sqlExpression, value2.sqlExpression] + values.map(\.sqlExpression))
}

#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC








public func max(
    _ value: some SQLSpecificExpressible,
    filter: (any SQLSpecificExpressible)? = nil)
-> SQLExpression {
    .aggregateFunction("MAX", [value.sqlExpression], filter: filter?.sqlExpression)
}
#else








@available(iOS 14, macOS 10.16, tvOS 14, *) 
public func max(
    _ value: some SQLSpecificExpressible,
    filter: some SQLSpecificExpressible)
-> SQLExpression {
    .aggregateFunction("MAX", [value.sqlExpression], filter: filter.sqlExpression)
}









public func max(_ value: some SQLSpecificExpressible) -> SQLExpression {
    .aggregateFunction("MAX", [value.sqlExpression])
}
#endif









public func min(
    _ value1: any SQLSpecificExpressible,
    _ value2: any SQLExpressible,
    _ values: any SQLExpressible...
) -> SQLExpression {
    .simpleFunction("MIN", [value1.sqlExpression, value2.sqlExpression] + values.map(\.sqlExpression))
}

#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC








public func min(
    _ value: some SQLSpecificExpressible,
    filter: (any SQLSpecificExpressible)? = nil) 
-> SQLExpression {
    .aggregateFunction("MIN", [value.sqlExpression], filter: filter?.sqlExpression)
}
#else








@available(iOS 14, macOS 10.16, tvOS 14, *) 
public func min(
    _ value: some SQLSpecificExpressible,
    filter: some SQLSpecificExpressible)
-> SQLExpression {
    .aggregateFunction("MIN", [value.sqlExpression], filter: filter.sqlExpression)
}









public func min(_ value: some SQLSpecificExpressible) -> SQLExpression {
    .aggregateFunction("MIN", [value.sqlExpression])
}
#endif

#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC












public func sum(
    _ value: some SQLSpecificExpressible,
    orderBy ordering: (any SQLOrderingTerm)? = nil,
    filter: (any SQLSpecificExpressible)? = nil)
-> SQLExpression
{
    .aggregateFunction(
        "SUM", [value.sqlExpression],
        ordering: ordering?.sqlOrdering,
        filter: filter?.sqlExpression)
}
#else












@available(iOS 14, macOS 10.16, tvOS 14, *) 
public func sum(
    _ value: some SQLSpecificExpressible,
    filter: some SQLSpecificExpressible)
-> SQLExpression {
    .aggregateFunction(
        "SUM", [value.sqlExpression],
        filter: filter.sqlExpression)
}













public func sum(_ value: some SQLSpecificExpressible) -> SQLExpression {
    .aggregateFunction("SUM", [value.sqlExpression])
}
#endif

#if GRDBCUSTOMSQLITE || SQLITE_HAS_CODEC












public func total(
    _ value: some SQLSpecificExpressible,
    orderBy ordering: (any SQLOrderingTerm)? = nil,
    filter: (any SQLSpecificExpressible)? = nil)
-> SQLExpression
{
    .aggregateFunction(
        "TOTAL", [value.sqlExpression],
        ordering: ordering?.sqlOrdering,
        filter: filter?.sqlExpression)
}
#else












@available(iOS 14, macOS 10.16, tvOS 14, *) 
public func total(
    _ value: some SQLSpecificExpressible,
    filter: some SQLSpecificExpressible)
-> SQLExpression {
    .aggregateFunction(
        "TOTAL", [value.sqlExpression],
        filter: filter.sqlExpression)
}













public func total(_ value: some SQLSpecificExpressible) -> SQLExpression {
    .aggregateFunction("TOTAL", [value.sqlExpression])
}
#endif



extension SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    public var capitalized: SQLExpression {
        DatabaseFunction.capitalize(sqlExpression)
    }
    
    
    
    
    
    
    
    
    
    public var lowercased: SQLExpression {
        DatabaseFunction.lowercase(sqlExpression)
    }
    
    
    
    
    
    
    
    
    
    public var uppercased: SQLExpression {
        DatabaseFunction.uppercase(sqlExpression)
    }
}

extension SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    public var localizedCapitalized: SQLExpression {
        DatabaseFunction.localizedCapitalize(sqlExpression)
    }
    
    
    
    
    
    
    
    
    
    public var localizedLowercased: SQLExpression {
        DatabaseFunction.localizedLowercase(sqlExpression)
    }
    
    
    
    
    
    
    
    
    
    public var localizedUppercased: SQLExpression {
        DatabaseFunction.localizedUppercase(sqlExpression)
    }
}






public enum SQLDateModifier: SQLSpecificExpressible, Sendable {
    
    case second(Double)
    
    
    case minute(Int)
    
    
    case hour(Int)
    
    
    case day(Int)
    
    
    case month(Int)
    
    
    case year(Int)
    
    
    case startOfDay
    
    
    case startOfMonth
    
    
    case startOfYear
    
    
    case weekday(Int)
    
    
    case unixEpoch
    
    
    case localTime
    
    
    case utc
    
    public var sqlExpression: SQLExpression {
        rawValue.sqlExpression
    }
    
    var rawValue: String {
        switch self {
        case let .day(value):
            return "\(value) days"
        case let .hour(value):
            return "\(value) hours"
        case let .minute(value):
            return "\(value) minutes"
        case let .second(value):
            return "\(value) seconds"
        case let .month(value):
            return "\(value) months"
        case let .year(value):
            return "\(value) years"
        case .startOfMonth:
            return "start of month"
        case .startOfYear:
            return "start of year"
        case .startOfDay:
            return "start of day"
        case let .weekday(value):
            return "weekday \(value)"
        case .unixEpoch:
            return "unixepoch"
        case .localTime:
            return "localtime"
        case .utc:
            return "utc"
        }
    }
}














public func julianDay(_ value: some SQLSpecificExpressible, _ modifiers: SQLDateModifier...) -> SQLExpression {
    .function("JULIANDAY", [value.sqlExpression] + modifiers.map(\.sqlExpression))
}
















public func dateTime(_ value: some SQLSpecificExpressible, _ modifiers: SQLDateModifier...) -> SQLExpression {
    .function("DATETIME", [value.sqlExpression] + modifiers.map(\.sqlExpression))
}
