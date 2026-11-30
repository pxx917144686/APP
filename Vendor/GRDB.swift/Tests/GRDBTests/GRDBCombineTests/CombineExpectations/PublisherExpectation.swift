#if canImport(Combine)
import XCTest


public enum PublisherExpectations { }



public protocol _PublisherExpectationBase {
    
    
    func _setup(_ expectation: XCTestExpectation)
    
    
    
    func _makeWaiter() -> XCTWaiter?
}

extension _PublisherExpectationBase {
    public func _makeWaiter() -> XCTWaiter? { nil }
}




































public protocol PublisherExpectation: _PublisherExpectationBase {
    
    associatedtype Output
    
    
    
    
    
    
    
    
    
    
    
    
    
    func get() throws -> Output
}

extension XCTestCase {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func wait<R: PublisherExpectation>(
        for publisherExpectation: R,
        timeout: TimeInterval,
        description: String = "")
        throws -> R.Output
    {
        let expectation = self.expectation(description: description)
        publisherExpectation._setup(expectation)
        if let waiter = publisherExpectation._makeWaiter() {
            waiter.wait(for: [expectation], timeout: timeout)
        } else {
            wait(for: [expectation], timeout: timeout)
        }
        return try publisherExpectation.get()
    }
}
#endif
