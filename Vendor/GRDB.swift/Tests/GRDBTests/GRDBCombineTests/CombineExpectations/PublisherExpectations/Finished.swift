#if canImport(Combine)
import XCTest

















extension PublisherExpectations {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public struct Finished<Input, Failure: Error>: PublisherExpectation {
        let recorder: Recorder<Input, Failure>
        
        public func _setup(_ expectation: XCTestExpectation) {
            recorder.fulfillOnCompletion(expectation)
        }
        
        
        
        
        
        
        
        
        
        
        
        
        public func get() throws {
            try recorder.value { (_, completion, remainingElements, consume) in
                guard let completion else {
                    consume(remainingElements.count)
                    return
                }
                if case let .failure(error) = completion {
                    throw error
                }
            }
        }
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        public var inverted: Inverted<Self> {
            return Inverted(base: self)
        }
    }
}
#endif
