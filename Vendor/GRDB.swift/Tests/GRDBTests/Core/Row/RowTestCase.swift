import XCTest
import GRDB

class RowTestCase: GRDBTestCase {
    
    func assertRowRawValueEqual<T: Equatable>(_ row: Row, index: Int, value: T) {
        
        do {
            let v = row[index]
            XCTAssertEqual(v as! T, value)
        }
        
        
        XCTAssertEqual(row[index] as! T, value)

        
        if let v = row[index] as? T {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
    }
    
    func assertRowRawValueEqual<T: Equatable>(_ row: Row, name: String, value: T) {
        
        let v = row[name]
        XCTAssertEqual(v as! T, value)
        
        
        XCTAssertEqual(row[name] as! T, value)
        
        
        if let v = row[name] as? T {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
    }
    
    func assertRowRawValueEqual<T: Equatable>(_ row: Row, column: Column, value: T) {
        
        let v = row[column]
        XCTAssertEqual(v as! T, value)
        
        
        XCTAssertEqual(row[column] as! T, value)
        
        
        if let v = row[column] as? T {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
    }
    
    func assertRowConvertedValueEqual<T: Equatable & DatabaseValueConvertible>(_ row: Row, index: Int, value: T) throws {
        
        XCTAssertEqual(row[index] as T, value)
        
        
        XCTAssertEqual(row[index]! as T, value)
        
        
        XCTAssertEqual((row[index] as T?)!, value)
        
        
        if let v = row[index] as T? {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
        
        
        try XCTAssertEqual(row.decode(T.self, atIndex: index), value)
        
        
        try XCTAssertEqual(row.decode(atIndex: index) as T, value)
    }
    
    func assertRowConvertedValueEqual<T: Equatable & DatabaseValueConvertible>(_ row: Row, name: String, value: T) throws {
        
        XCTAssertEqual(row[name] as T, value)
        
        
        XCTAssertEqual(row[name]! as T, value)
        
        
        XCTAssertEqual((row[name] as T?)!, value)
        
        
        if let v = row[name] as T? {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
        
        
        try XCTAssertEqual(row.decode(T.self, forColumn: name), value)
        
        
        try XCTAssertEqual(row.decode(forColumn: name) as T, value)
    }
    
    func assertRowConvertedValueEqual<T: Equatable & DatabaseValueConvertible>(_ row: Row, column: Column, value: T) throws {
        
        XCTAssertEqual(row[column] as T, value)
        
        
        XCTAssertEqual(row[column]! as T, value)
        
        
        XCTAssertEqual((row[column] as T?)!, value)
        
        
        if let v = row[column] as T? {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
        
        
        try XCTAssertEqual(row.decode(T.self, forColumn: column), value)
        
        
        try XCTAssertEqual(row.decode(forColumn: column) as T, value)
    }
    
    func assertRowConvertedValueEqual<T: Equatable & DatabaseValueConvertible & StatementColumnConvertible>(_ row: Row, index: Int, value: T) throws {
        
        XCTAssertEqual(row[index] as T, value)
        
        
        XCTAssertEqual(row[index]! as T, value)
        
        
        XCTAssertEqual((row[index] as T?)!, value)
        
        
        if let v = row[index] as T? {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
        
        
        try XCTAssertEqual(row.decode(T.self, atIndex: index), value)
        
        
        try XCTAssertEqual(row.decode(atIndex: index) as T, value)
    }
    
    func assertRowConvertedValueEqual<T: Equatable & DatabaseValueConvertible & StatementColumnConvertible>(_ row: Row, name: String, value: T) throws {
        
        XCTAssertEqual(row[name] as T, value)
        
        
        XCTAssertEqual(row[name]! as T, value)
        
        
        XCTAssertEqual((row[name] as T?)!, value)
        
        
        if let v = row[name] as T? {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
        
        
        try XCTAssertEqual(row.decode(T.self, forColumn: name), value)
        
        
        try XCTAssertEqual(row.decode(forColumn: name) as T, value)
    }
    
    func assertRowConvertedValueEqual<T: Equatable & DatabaseValueConvertible & StatementColumnConvertible>(_ row: Row, column: Column, value: T) throws {
        
        XCTAssertEqual(row[column] as T, value)
        
        
        XCTAssertEqual(row[column]! as T, value)
        
        
        XCTAssertEqual((row[column] as T?)!, value)
        
        
        if let v = row[column] as T? {
            XCTAssertEqual(v, value)
        } else {
            XCTFail("expected successful extraction")
        }
        
        
        try XCTAssertEqual(row.decode(T.self, forColumn: column), value)
        
        
        try XCTAssertEqual(row.decode(forColumn: column) as T, value)
    }
}
