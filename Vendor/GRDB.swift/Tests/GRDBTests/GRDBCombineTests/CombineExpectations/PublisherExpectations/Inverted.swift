#if canImport(Combine)
import XCTest

extension PublisherExpectations {
    
    
    
    
    
    
    
    
    
    
    
    
    
    public struct Inverted<Base: PublisherExpectation>: PublisherExpectation {
        let base: Base
        
        public func _setup(_ expectation: XCTestExpectation) {
            base._setup(expectation)
            expectation.isInverted.toggle()
        }
        
        public func get() throws -> Base.Output {
            try base.get()
        }
    }
}
#endif
