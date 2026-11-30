extension SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func == (lhs: Self, rhs: (any SQLExpressible)?) -> SQLExpression {
        .equal(lhs.sqlExpression, rhs?.sqlExpression ?? .null)
    }
    
    
    public static func == (lhs: Self, rhs: Bool) -> SQLExpression {
        if rhs {
            return lhs.sqlExpression.is(.true)
        } else {
            return lhs.sqlExpression.is(.false)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func == (lhs: (any SQLExpressible)?, rhs: Self) -> SQLExpression {
        .equal(lhs?.sqlExpression ?? .null, rhs.sqlExpression)
    }
    
    
    public static func == (lhs: Bool, rhs: Self) -> SQLExpression {
        if lhs {
            return rhs.sqlExpression.is(.true)
        } else {
            return rhs.sqlExpression.is(.false)
        }
    }
    
    
    public static func == (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .equal(lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func != (lhs: Self, rhs: (any SQLExpressible)?) -> SQLExpression {
        !(lhs == rhs)
    }
    
    
    public static func != (lhs: Self, rhs: Bool) -> SQLExpression {
        !(lhs == rhs)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static func != (lhs: (any SQLExpressible)?, rhs: Self) -> SQLExpression {
        !(lhs == rhs)
    }
    
    
    public static func != (lhs: Bool, rhs: Self) -> SQLExpression {
        !(lhs == rhs)
    }
    
    
    public static func != (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        !(lhs == rhs)
    }
    
    
    public static func === (lhs: Self, rhs: (any SQLExpressible)?) -> SQLExpression {
        .compare(.is, lhs.sqlExpression, rhs?.sqlExpression ?? .null)
    }
    
    
    public static func === (lhs: (any SQLExpressible)?, rhs: Self) -> SQLExpression {
        if let lhs {
            return .compare(.is, lhs.sqlExpression, rhs.sqlExpression)
        } else {
            return .compare(.is, rhs.sqlExpression, .null)
        }
    }
    
    
    public static func === (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .compare(.is, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func !== (lhs: Self, rhs: (any SQLExpressible)?) -> SQLExpression {
        !(lhs === rhs)
    }
    
    
    public static func !== (lhs: (any SQLExpressible)?, rhs: Self) -> SQLExpression {
        !(lhs === rhs)
    }
    
    
    public static func !== (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        !(lhs === rhs)
    }
    
    
    
    
    public static func < (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.lessThan, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static  func < (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.lessThan, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func < (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.lessThan, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func <= (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.lessThanOrEqual, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func <= (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.lessThanOrEqual, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func <= (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.lessThanOrEqual, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func > (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.greaterThan, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func > (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.greaterThan, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func > (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.greaterThan, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func >= (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.greaterThanOrEqual, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func >= (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.greaterThanOrEqual, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func >= (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.greaterThanOrEqual, lhs.sqlExpression, rhs.sqlExpression)
    }
}



extension Range where Bound: SQLExpressible {
    
    
    
    
    
    
    
    
    
    public func contains(_ element: some SQLSpecificExpressible) -> SQLExpression {
        (element >= lowerBound) && (element < upperBound)
    }
}

extension ClosedRange where Bound: SQLExpressible {
    
    
    
    
    
    
    
    
    
    public func contains(_ element: some SQLSpecificExpressible) -> SQLExpression {
        .between(
            expression: element.sqlExpression,
            lowerBound: lowerBound.sqlExpression,
            upperBound: upperBound.sqlExpression)
    }
}

extension CountableRange where Bound: SQLExpressible {
    
    
    
    
    
    
    
    
    
    public func contains(_ element: some SQLSpecificExpressible) -> SQLExpression {
        (element >= lowerBound) && (element < upperBound)
    }
}

extension CountableClosedRange where Bound: SQLExpressible {
    
    
    
    
    
    
    
    
    
    public func contains(_ element: some SQLSpecificExpressible) -> SQLExpression {
        .between(
            expression: element.sqlExpression,
            lowerBound: lowerBound.sqlExpression,
            upperBound: upperBound.sqlExpression)
    }
}

extension Sequence where Element: SQLExpressible {
    
    
    
    
    
    
    
    
    
    public func contains(_ element: some SQLSpecificExpressible) -> SQLExpression {
        SQLCollection.array(map(\.sqlExpression)).contains(element.sqlExpression)
    }
}

extension Sequence where Element == any SQLExpressible {
    
    
    
    
    
    
    
    
    
    public func contains(_ element: some SQLSpecificExpressible) -> SQLExpression {
        SQLCollection.array(map(\.sqlExpression)).contains(element.sqlExpression)
    }
}




extension SQLSpecificExpressible {
    
    public static func * (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .associativeBinary(.multiply, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func * (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .associativeBinary(.multiply, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func * (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .associativeBinary(.multiply, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func / (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.divide, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func / (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.divide, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func / (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.divide, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func + (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .associativeBinary(.add, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func + (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .associativeBinary(.add, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func + (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .associativeBinary(.add, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static prefix func - (value: Self) -> SQLExpression {
        .unary(.minus, value.sqlExpression)
    }
    
    
    public static func - (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.subtract, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func - (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.subtract, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func - (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.subtract, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    
    
    
    public static func && (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .associativeBinary(.and, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func && (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .associativeBinary(.and, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func && (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .associativeBinary(.and, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func || (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .associativeBinary(.or, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func || (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .associativeBinary(.or, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func || (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .associativeBinary(.or, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public static prefix func ! (value: Self) -> SQLExpression {
        value.sqlExpression.is(.falsey)
    }
}



extension SQLSpecificExpressible {
    
    public static func & (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .associativeBinary(.bitwiseAnd, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func & (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .associativeBinary(.bitwiseAnd, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func & (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .associativeBinary(.bitwiseAnd, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func | (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .associativeBinary(.bitwiseOr, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func | (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .associativeBinary(.bitwiseOr, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func | (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .associativeBinary(.bitwiseOr, [lhs.sqlExpression, rhs.sqlExpression])
    }
    
    
    public static func << (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.leftShift, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func << (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.leftShift, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func << (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.leftShift, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func >> (lhs: Self, rhs: some SQLExpressible) -> SQLExpression {
        .binary(.rightShift, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func >> (lhs: some SQLExpressible, rhs: Self) -> SQLExpression {
        .binary(.rightShift, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static func >> (lhs: Self, rhs: some SQLSpecificExpressible) -> SQLExpression {
        .binary(.rightShift, lhs.sqlExpression, rhs.sqlExpression)
    }
    
    
    public static prefix func ~ (value: Self) -> SQLExpression {
        .unary(.bitwiseNot, value.sqlExpression)
    }
}



extension SQLSpecificExpressible {
    
    
    
    
    
    
    
    
    
    
    
    public func like(_ pattern: some SQLExpressible, escape: (any SQLExpressible)? = nil) -> SQLExpression {
        .escapableBinary(.like, sqlExpression, pattern.sqlExpression, escape: escape?.sqlExpression)
    }
}
