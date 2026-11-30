#if canImport(Combine)
import XCTest

extension PublisherExpectations {
    
    
    
    public struct Map<Base: PublisherExpectation, Output>: PublisherExpectation {
        let base: Base
        let transform: (Base.Output) throws -> Output
        
        public func _setup(_ expectation: XCTestExpectation) {
            base._setup(expectation)
        }
        
        public func get() throws -> Output {
            try transform(base.get())
        }
    }
}

extension PublisherExpectation {
    
    
    func map<T>(_ transform: @escaping (Output) throws -> T) -> PublisherExpectations.Map<Self, T> {
        PublisherExpectations.Map(base: self, transform: transform)
    }
}
#endif
