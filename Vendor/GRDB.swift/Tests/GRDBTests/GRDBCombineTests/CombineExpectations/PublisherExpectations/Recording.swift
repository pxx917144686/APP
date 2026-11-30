#if canImport(Combine)
import Combine
import XCTest

extension PublisherExpectations {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public struct Recording<Input, Failure: Error>: PublisherExpectation {
        let recorder: Recorder<Input, Failure>
        
        public func _setup(_ expectation: XCTestExpectation) {
            recorder.fulfillOnCompletion(expectation)
        }
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        public func get() throws -> Record<Input, Failure>.Recording {
            try recorder.value { (elements, completion, remainingElements, consume) in
                if let completion {
                    consume(remainingElements.count)
                    return Record<Input, Failure>.Recording(output: elements, completion: completion)
                } else {
                    throw RecordingError.notCompleted
                }
            }
        }
    }
}
#endif
