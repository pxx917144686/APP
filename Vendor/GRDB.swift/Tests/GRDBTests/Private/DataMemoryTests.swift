
#if GRDBCIPHER 
import SQLCipher
#elseif GRDBFRAMEWORK 
import SQLite3
#elseif GRDBCUSTOMSQLITE 
#elseif SQLCipher
import SQLCipher
#else 
import GRDBSQLite
#endif

import XCTest
@testable import GRDB

class DataMemoryTests: GRDBTestCase {
    
    func testMemoryBehavior() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.inDatabase { db in
            
            
            
            let data = Data(repeating: 0xaa, count: 15)
            
            do {
                let rows = try Row.fetchCursor(db, sql: "SELECT ?", arguments: [data])
                while let row = try rows.next() {
                    let blobPointer = sqlite3_column_blob(row.sqliteStatement, 0)
                    
                    do {
                        
                        let copiedData: Data = row[0]
                        XCTAssertEqual(copiedData, data)
                        copiedData.withUnsafeBytes {
                            XCTAssertNotEqual($0.baseAddress, blobPointer)
                        }
                    }
                    
                    do {
                        
                        try row.withUnsafeData(atIndex: 0) { nonCopiedData in
                            XCTAssertEqual(nonCopiedData, data)
                            nonCopiedData!.withUnsafeBytes {
                                XCTAssertEqual($0.baseAddress, blobPointer)
                            }
                        }
                    }
                }
            }
            
            do {
                let adapter = ScopeAdapter(["nested": SuffixRowAdapter(fromIndex: 0)])
                let rows = try Row.fetchCursor(db, sql: "SELECT ?", arguments: [data], adapter: adapter)
                while let row = try rows.next() {
                    let blobPointer = sqlite3_column_blob(row.unadapted.sqliteStatement, 0)
                    let nestedRow = row.scopes["nested"]!
                    
                    do {
                        
                        let copiedData: Data = nestedRow[0]
                        XCTAssertEqual(copiedData, data)
                        copiedData.withUnsafeBytes {
                            XCTAssertNotEqual($0.baseAddress, blobPointer)
                        }
                    }
                    
                    do {
                        
                        try nestedRow.withUnsafeData(atIndex: 0) { nonCopiedData in
                            XCTAssertEqual(nonCopiedData, data)
                            nonCopiedData!.withUnsafeBytes {
                                XCTAssertEqual($0.baseAddress, blobPointer)
                            }
                        }
                    }
                }
            }
            
            do {
                let row = try Row.fetchOne(db, sql: "SELECT ?", arguments: [data])!
                let dbValue = row.first!.1 
                switch dbValue.storage {
                case .blob(let data):
                    try data.withUnsafeBytes { buffer in
                        do {
                            
                            let nonCopiedData: Data = row[0]
                            XCTAssertEqual(nonCopiedData, data)
                            nonCopiedData.withUnsafeBytes { nonCopiedBuffer in
                                XCTAssertEqual(nonCopiedBuffer.baseAddress, buffer.baseAddress)
                            }
                        }
                        
                        do {
                            
                            try row.withUnsafeData(atIndex: 0) { nonCopiedData in
                                XCTAssertEqual(nonCopiedData, data)
                                nonCopiedData!.withUnsafeBytes { nonCopiedBuffer in
                                    XCTAssertEqual(nonCopiedBuffer.baseAddress, buffer.baseAddress)
                                }
                            }
                        }
                    }
                default:
                    XCTFail("Not a blob")
                }
            }
        }
    }
    
    @available(*, deprecated)
    func testDeprecatedMemoryBehavior() throws {
        let dbQueue = try makeDatabaseQueue()
        try dbQueue.inDatabase { db in
            
            
            
            let data = Data(repeating: 0xaa, count: 15)
            
            do {
                let rows = try Row.fetchCursor(db, sql: "SELECT ?", arguments: [data])
                while let row = try rows.next() {
                    let blobPointer = sqlite3_column_blob(row.sqliteStatement, 0)
                    
                    let nonCopiedData = row.dataNoCopy(atIndex: 0)!
                    XCTAssertEqual(nonCopiedData, data)
                    nonCopiedData.withUnsafeBytes {
                        XCTAssertEqual($0.baseAddress, blobPointer)
                    }
                }
            }
            
            do {
                let adapter = ScopeAdapter(["nested": SuffixRowAdapter(fromIndex: 0)])
                let rows = try Row.fetchCursor(db, sql: "SELECT ?", arguments: [data], adapter: adapter)
                while let row = try rows.next() {
                    let blobPointer = sqlite3_column_blob(row.unadapted.sqliteStatement, 0)
                    let nestedRow = row.scopes["nested"]!
                    
                    let nonCopiedData = nestedRow.dataNoCopy(atIndex: 0)!
                    XCTAssertEqual(nonCopiedData, data)
                    nonCopiedData.withUnsafeBytes {
                        XCTAssertEqual($0.baseAddress, blobPointer)
                    }
                }
            }
            
            do {
                let row = try Row.fetchOne(db, sql: "SELECT ?", arguments: [data])!
                let dbValue = row.first!.1 
                switch dbValue.storage {
                case .blob(let data):
                    data.withUnsafeBytes { buffer in
                        
                        let nonCopiedData = row.dataNoCopy(atIndex: 0)!
                        XCTAssertEqual(nonCopiedData, data)
                        nonCopiedData.withUnsafeBytes { nonCopiedBuffer in
                            XCTAssertEqual(nonCopiedBuffer.baseAddress, buffer.baseAddress)
                        }
                    }
                default:
                    XCTFail("Not a blob")
                }
            }
        }
    }
}
