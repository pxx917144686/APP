import Foundation


public enum SharedValueObservationExtent: Sendable {
    
    
    
    
    
    
    
    case observationLifetime
    
    
    
    
    
    
    
    case whileObserved
}

extension ValueObservation {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func shared(
        in reader: any DatabaseReader,
        scheduling scheduler: some ValueObservationScheduler = .async(onQueue: .main),
        extent: SharedValueObservationExtent = .whileObserved)
    -> SharedValueObservation<Reducer.Value>
    where Reducer: ValueReducer
    {
        SharedValueObservation(scheduling: scheduler, extent: extent) { onError, onChange in
            self.start(in: reader, scheduling: scheduler, onError: onError, onChange: onChange)
        }
    }
}




































public final class SharedValueObservation<Element: Sendable>: @unchecked Sendable {
    
    private let scheduler: any ValueObservationScheduler
    private let extent: SharedValueObservationExtent
    private let startObservation: ValueObservationStart<Element>
    
    
    private let lock = NSLock()
    
    
    private var clients: [Client]
    private var currentSubscription: ValueObservationSubscription? 
    private var lastResult: Result<Element, Error>?
    
    
    
    
    
    private final class ValueObservationSubscription: @unchecked Sendable {
        
        
        var cancellable: AnyDatabaseCancellable?
    }
    
    private final class Client: Sendable {
        private let onError: @Sendable (Error) -> Void
        private let onChange: @Sendable (Element) -> Void
        private let stateMutex = Mutex(State())
        
        private struct State {
            var isCancelled = false
            
            
            
            var shouldDiscardInitialResult = false
        }
        
        init(
            onError: @escaping @Sendable (Error) -> Void,
            onChange: @escaping @Sendable (Element) -> Void
        ) {
            self.onError = onError
            self.onChange = onChange
        }
        
        
        
        func notifyInitial(_ result: Result<Element, Error>) {
            guard shouldNotifyInitialResult() else { return }
            switch result {
            case let .failure(error):
                onError(error)
            case let .success(value):
                onChange(value)
            }
        }
        
        
        func notifyChange(_ value: Element) {
            guard shouldNotifyValueObservationEvent() else { return }
            onChange(value)
        }
        
        
        func notifyError(_ error: Error) {
            guard shouldNotifyValueObservationEvent() else { return }
            onError(error)
        }
        
        
        func cancel() {
            stateMutex.withLock { $0.isCancelled = true }
        }
        
        
        private func shouldNotifyValueObservationEvent() -> Bool {
            stateMutex.withLock { state in
                if state.isCancelled { return false }
                
                
                state.shouldDiscardInitialResult = true
                return true
            }
        }
        
        
        
        private func shouldNotifyInitialResult() -> Bool {
            stateMutex.withLock { state in
                !state.isCancelled && !state.shouldDiscardInitialResult
            }
        }
    }
    
    fileprivate init(
        scheduling scheduler: some ValueObservationScheduler,
        extent: SharedValueObservationExtent,
        startObservation: @escaping ValueObservationStart<Element>)
    {
        self.scheduler = scheduler
        self.extent = extent
        self.startObservation = startObservation
        self.clients = []
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @preconcurrency public func start(
        onError: @escaping @Sendable (Error) -> Void,
        onChange: @escaping @Sendable (Element) -> Void)
    -> AnyDatabaseCancellable
    {
        let client = Client(onError: onError, onChange: onChange)
        let (newSubscription, lastResult) = lock.withLock {
            
            clients.append(client)
            
            
            
            
            
            
            
            if currentSubscription != nil {
                return (ValueObservationSubscription?.none, self.lastResult)
            }
            let newSubscription = ValueObservationSubscription()
            currentSubscription = newSubscription
            return (newSubscription, nil)
        }
        
        
        if let newSubscription {
            
            
            let cancellable = startObservation(
                
                { [weak self, weak newSubscription] error in
                    guard let newSubscription else { return }
                    self?.handleError(error, from: newSubscription)
                },
                
                { [weak self, weak newSubscription] element in
                    guard let newSubscription else { return }
                    self?.handleChange(element, from: newSubscription)
                })
            
            
            
            
            let discardedCancellable: AnyDatabaseCancellable? = lock.withLock {
                guard currentSubscription === newSubscription else {
                    return cancellable
                }
                newSubscription.cancellable = cancellable
                return nil
            }
            discardedCancellable?.cancel()
        } else if let lastResult {
            
            
            
            scheduler.scheduleInitial {
                client.notifyInitial(lastResult)
            }
        }
        
        return AnyDatabaseCancellable {
            
            self.handleCancel(client)
        }
    }
    
#if canImport(Combine)
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func publisher() -> DatabasePublishers.Value<Element> {
        DatabasePublishers.Value { onError, onChange in
            self.start(onError: onError, onChange: onChange)
        }
    }
#endif
    
    private func handleError(_ error: Error, from source: ValueObservationSubscription) {
        let (notifiedClients, stoppedCancellable) = lock.withLock {
            guard source === currentSubscription else {
                return ([Client](), AnyDatabaseCancellable?.none)
            }
            
            
            let notifiedClients = clients
            var stoppedCancellable: AnyDatabaseCancellable?
            clients = []
            if extent == .whileObserved {
                stoppedCancellable = stopObservation()
            } else {
                lastResult = .failure(error)
            }
            
            return (notifiedClients, stoppedCancellable)
        }
        
        
        stoppedCancellable?.cancel()
        for client in notifiedClients {
            client.notifyError(error)
        }
    }
    
    private func handleChange(_ value: Element, from source: ValueObservationSubscription) {
        let notifiedClients = lock.withLock {
            guard source === currentSubscription else {
                return [Client]()
            }
            
            
            lastResult = .success(value)
            return clients
        }
        
        
        for client in notifiedClients {
            client.notifyChange(value)
        }
    }
    
    private func handleCancel(_ client: Client) {
        
        
        client.cancel()
        
        let stoppedCancellable = lock.withLock {
            
            clients.removeFirst(where: { $0 === client })
            if clients.isEmpty && extent == .whileObserved {
                return stopObservation()
            }
            return nil
        }
        
        
        stoppedCancellable?.cancel()
    }
    
    
    
    
    
    private func stopObservation() -> AnyDatabaseCancellable? {
        let stoppedCancellable = currentSubscription?.cancellable
        currentSubscription = nil
        lastResult = nil
        return stoppedCancellable
    }
}

extension SharedValueObservation {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func values(bufferingPolicy: AsyncValueObservation<Element>.BufferingPolicy = .unbounded)
    -> AsyncValueObservation<Element>
    {
        AsyncValueObservation(bufferingPolicy: bufferingPolicy) { onError, onChange in
            self.start(onError: onError, onChange: onChange)
        }
    }
}
