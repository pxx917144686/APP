#if canImport(Combine)
import Combine
import XCTest












public class Recorder<Input, Failure: Error>: Subscriber {
    public typealias Input = Input
    public typealias Failure = Failure
    
    private enum RecorderExpectation {
        case onInput(XCTestExpectation, remainingCount: Int)
        case onCompletion(XCTestExpectation)
        
        var expectation: XCTestExpectation {
            switch self {
            case let .onCompletion(expectation):
                return expectation
            case let .onInput(expectation, remainingCount: _):
                return expectation
            }
        }
    }
    
    
    private enum State {
        
        
        case waitingForSubscription(RecorderExpectation?)
        
        
        
        case subscribed(Subscription, RecorderExpectation?, [Input])
        
        
        
        case completed([Input], Subscribers.Completion<Failure>)
        
        var elementsAndCompletion: (elements: [Input], completion: Subscribers.Completion<Failure>?) {
            switch self {
            case .waitingForSubscription:
                return (elements: [], completion: nil)
            case let .subscribed(_, _, elements):
                return (elements: elements, completion: nil)
            case let .completed(elements, completion):
                return (elements: elements, completion: completion)
            }
        }
        
        var recorderExpectation: RecorderExpectation? {
            switch self {
            case let .waitingForSubscription(exp), let .subscribed(_, exp, _):
                return exp
            case .completed:
                return nil
            }
        }
    }
    
    private let lock = NSLock()
    private var state = State.waitingForSubscription(nil)
    private var consumedCount = 0
    
    
    var elementsAndCompletion: (elements: [Input], completion: Subscribers.Completion<Failure>?) {
        synchronized {
            state.elementsAndCompletion
        }
    }
    
    
    fileprivate init() { }
    
    deinit {
        if case let .subscribed(subscription, _, _) = state {
            subscription.cancel()
        }
    }
    
    private func synchronized<T>(_ execute: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try execute()
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    func fulfillOnInput(_ expectation: XCTestExpectation, includingConsumed: Bool) {
        lock.lock()
        
        preconditionCanFulfillExpectation()
        
        let expectedFulfillmentCount = expectation.expectedFulfillmentCount
        
        switch state {
        case .waitingForSubscription:
            let exp = RecorderExpectation.onInput(expectation, remainingCount: expectedFulfillmentCount)
            state = .waitingForSubscription(exp)
            lock.unlock()
            
        case let .subscribed(subscription, _, elements):
            let maxFulfillmentCount = includingConsumed
            ? elements.count
            : elements.count - consumedCount
            let fulfillmentCount = min(expectedFulfillmentCount, maxFulfillmentCount)
            
            let remainingCount = expectedFulfillmentCount - fulfillmentCount
            if remainingCount > 0 {
                let exp = RecorderExpectation.onInput(expectation, remainingCount: remainingCount)
                state = .subscribed(subscription, exp, elements)
            }
            lock.unlock()
            expectation.fulfill(count: fulfillmentCount)
            
        case .completed:
            lock.unlock()
            expectation.fulfill(count: expectedFulfillmentCount)
        }
    }
    
    
    
    func fulfillOnCompletion(_ expectation: XCTestExpectation) {
        lock.lock()
        
        preconditionCanFulfillExpectation()
        
        switch state {
        case .waitingForSubscription:
            let exp = RecorderExpectation.onCompletion(expectation)
            state = .waitingForSubscription(exp)
            lock.unlock()
            
        case let .subscribed(subscription, _, elements):
            let exp = RecorderExpectation.onCompletion(expectation)
            state = .subscribed(subscription, exp, elements)
            lock.unlock()
            
        case .completed:
            lock.unlock()
            expectation.fulfill()
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    func value<T>(_ value: (
        _ elements: [Input],
        _ completion: Subscribers.Completion<Failure>?,
        _ remainingElements: ArraySlice<Input>,
        _ consume: (_ count: Int) -> ()) throws -> T)
    rethrows -> T
    {
        try synchronized {
            let (elements, completion) = state.elementsAndCompletion
            let remainingElements = elements[consumedCount...]
            return try value(elements, completion, remainingElements, { count in
                precondition(count >= 0)
                precondition(count <= remainingElements.count)
                consumedCount += count
            })
        }
    }
    
    
    
    
    
    
    
    
    private func preconditionCanFulfillExpectation() {
        if let exp = state.recorderExpectation {
            
            
            
            
            
            precondition(exp.expectation.isInverted, "Already waiting for an expectation")
        }
    }
    
    
    
    public func receive(subscription: Subscription) {
        synchronized {
            switch state {
            case let .waitingForSubscription(exp):
                state = .subscribed(subscription, exp, [])
            default:
                XCTFail("Publisher recorder is already subscribed")
            }
        }
        subscription.request(.unlimited)
    }
    
    public func receive(_ input: Input) -> Subscribers.Demand {
        lock.lock()
        
        switch state {
        case let .subscribed(subscription, exp, elements):
            var elements = elements
            elements.append(input)
            
            if case let .onInput(expectation, remainingCount: remainingCount) = exp {
                assert(remainingCount > 0)
                expectation.fulfill()
                if remainingCount > 1 {
                    let exp = RecorderExpectation.onInput(expectation, remainingCount: remainingCount - 1)
                    state = .subscribed(subscription, exp, elements)
                } else {
                    state = .subscribed(subscription, nil, elements)
                }
            } else {
                state = .subscribed(subscription, exp, elements)
            }
            
            lock.unlock()
            return .unlimited
            
        case .waitingForSubscription:
            lock.unlock()
            XCTFail("Publisher recorder got unexpected input before subscription: \(String(reflecting: input))")
            return .none
            
        case .completed:
            lock.unlock()
            XCTFail("Publisher recorder got unexpected input after completion: \(String(reflecting: input))")
            return .none
        }
    }
    
    public func receive(completion: Subscribers.Completion<Failure>) {
        lock.lock()
        
        switch state {
        case let .subscribed(_, exp, elements):
            if let exp {
                switch exp {
                case let .onCompletion(expectation):
                    expectation.fulfill()
                case let .onInput(expectation, remainingCount: remainingCount):
                    expectation.fulfill(count: remainingCount)
                }
            }
            state = .completed(elements, completion)
            lock.unlock()
            
        case .waitingForSubscription:
            lock.unlock()
            XCTFail("Publisher recorder got unexpected completion before subscription: \(String(describing: completion))")
            
        case .completed:
            lock.unlock()
            XCTFail("Publisher recorder got unexpected completion after completion: \(String(describing: completion))")
        }
    }
}



extension PublisherExpectations {
    
    public typealias Completion<Input, Failure: Error> = Map<Recording<Input, Failure>, Subscribers.Completion<Failure>>
    
    
    public typealias Elements<Input, Failure: Error> = Map<Recording<Input, Failure>, [Input]>
    
    
    public typealias Last<Input, Failure: Error> = Map<Elements<Input, Failure>, Input?>
    
    
    public typealias Single<Input, Failure: Error> = Map<Elements<Input, Failure>, Input>
}

extension Recorder {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var availableElements: PublisherExpectations.AvailableElements<Input, Failure> {
        PublisherExpectations.AvailableElements(recorder: self)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var completion: PublisherExpectations.Completion<Input, Failure> {
        recording.map { $0.completion }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var elements: PublisherExpectations.Elements<Input, Failure> {
        recording.map { recording in
            if case let .failure(error) = recording.completion {
                throw error
            }
            return recording.output
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var finished: PublisherExpectations.Finished<Input, Failure> {
        PublisherExpectations.Finished(recorder: self)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var last: PublisherExpectations.Last<Input, Failure> {
        elements.map { $0.last }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func next() -> PublisherExpectations.NextOne<Input, Failure> {
        PublisherExpectations.NextOne(recorder: self)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func next(_ count: Int) -> PublisherExpectations.Next<Input, Failure> {
        PublisherExpectations.Next(recorder: self, count: count)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func prefix(_ maxLength: Int) -> PublisherExpectations.Prefix<Input, Failure> {
        PublisherExpectations.Prefix(recorder: self, maxLength: maxLength)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var recording: PublisherExpectations.Recording<Input, Failure> {
        PublisherExpectations.Recording(recorder: self)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public var single: PublisherExpectations.Single<Input, Failure> {
        elements.map { elements in
            guard let element = elements.first else {
                throw RecordingError.notEnoughElements
            }
            if elements.count > 1 {
                throw RecordingError.tooManyElements
            }
            return element
        }
    }
}



extension Publisher {
    
    
    
    
    
    
    
    
    
    
    
    public func record() -> Recorder<Output, Failure> {
        let recorder = Recorder<Output, Failure>()
        subscribe(recorder)
        return recorder
    }
}



extension XCTestExpectation {
    fileprivate func fulfill(count: Int) {
        for _ in 0..<count {
            fulfill()
        }
    }
}
#endif

