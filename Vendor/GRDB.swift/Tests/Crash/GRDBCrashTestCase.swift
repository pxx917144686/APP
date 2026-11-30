import XCTest

class GRDBCrashTestCase: GRDBTestCase {
    
    
    
    func assertCrash(message: String, @noescape block: () throws -> ()) {
        do {
            try block()
            XCTFail("Crash expected: \(message)")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
