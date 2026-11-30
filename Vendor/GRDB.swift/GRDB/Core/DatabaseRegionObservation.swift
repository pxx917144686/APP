#if canImport(Combine)
import Combine
#endif
import Foundation

public struct DatabaseRegionObservation: Sendable {
    
    
    var observedRegion: @Sendable (Database) throws -> DatabaseRegion
}

extension DatabaseRegionObservation {
    
    
    
    
    
    
    
    
    
    
    
    public init(tracking regions: any DatabaseRegionConvertible...) {
        self.init(tracking: regions)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    public init(tracking regions: [any DatabaseRegionConvertible]) {
        self.init(observedRegion: DatabaseRegion.union(regions))
    }
}

extension DatabaseRegionObservation {
    
    private enum ObservationState: Sendable {
        case cancelled
        case pending
        case started(StrongReference<DatabaseRegionObserver>)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    @preconcurrency 
    public func start(
        in writer: any DatabaseWriter,
        onError: @escaping @Sendable (Error) -> Void,
        onChange: @escaping @Sendable (Database) -> Void)
    -> AnyDatabaseCancellable
    {
        let stateMutex = Mutex(ObservationState.pending)
        
        
        
        writer.unsafeReentrantWrite { db in
            do {
                let region = try observedRegion(db).observableRegion(db)
                stateMutex.withLock { state in
                    let observer = DatabaseRegionObserver(region: region, onChange: {
                        if case .cancelled = stateMutex.load() {
                            return
                        }
                        onChange($0)
                    })
                    
                    
                    
                    
                    
                    
                    db.add(transactionObserver: observer, extent: .observerLifetime)
                    
                    state = .started(StrongReference(observer))
                }
            } catch {
                onError(error)
            }
        }
        
        return AnyDatabaseCancellable {
            
            
            
            stateMutex.store(.cancelled)
        }
    }
}

#if canImport(Combine)
extension DatabaseRegionObservation {
    
    
    
    
    
    
    
    
    
    
    public func publisher(in writer: any DatabaseWriter) -> DatabasePublishers.DatabaseRegion {
        DatabasePublishers.DatabaseRegion(self, in: writer)
    }
}
#endif

private class DatabaseRegionObserver: TransactionObserver {
    let region: DatabaseRegion
    let onChange: @Sendable (Database) -> Void
    var isChanged = false
    
    init(region: DatabaseRegion, onChange: @escaping @Sendable (Database) -> Void) {
        self.region = region
        self.onChange = onChange
    }
    
    func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool {
        region.isModified(byEventsOfKind: eventKind)
    }
    
    func databaseDidChange() {
        isChanged = true
        stopObservingDatabaseChangesUntilNextTransaction()
    }
    
    func databaseDidChange(with event: DatabaseEvent) {
        if region.isModified(by: event) {
            isChanged = true
            stopObservingDatabaseChangesUntilNextTransaction()
        }
    }
    
    func databaseDidCommit(_ db: Database) {
        guard isChanged else { return }
        isChanged = false
        
        onChange(db)
    }
    
    func databaseDidRollback(_ db: Database) {
        isChanged = false
    }
}

#if canImport(Combine)
extension DatabasePublishers {
    
    
    
    public struct DatabaseRegion: Publisher {
        public typealias Output = Database
        public typealias Failure = Error
        
        let writer: any DatabaseWriter
        let observation: DatabaseRegionObservation
        
        init(_ observation: DatabaseRegionObservation, in writer: any DatabaseWriter) {
            self.writer = writer
            self.observation = observation
        }
        
        public func receive<S>(subscriber: S)
        where S: Subscriber & GRDBSendableMetatype,
              Failure == S.Failure,
              Output == S.Input
        {
            let subscription = DatabaseRegionSubscription(
                writer: writer,
                observation: observation,
                downstream: subscriber)
            subscriber.receive(subscription: subscription)
        }
    }
    
    private class DatabaseRegionSubscription<Downstream>:
        Subscription, @unchecked Sendable
    where Downstream: Subscriber & GRDBSendableMetatype,
          Downstream.Failure == Error,
          Downstream.Input == Database
    {
        
        
        private struct WaitingForDemand {
            let downstream: Downstream
            let writer: any DatabaseWriter
            let observation: DatabaseRegionObservation
        }
        
        private struct Observing {
            let downstream: Downstream
            let writer: any DatabaseWriter 
            var remainingDemand: Subscribers.Demand
        }
        
        private enum State {
            
            case waitingForDemand(WaitingForDemand)
            
            
            case observing(Observing)
            
            
            case finished
        }
        
        
        
        private var cancellable: AnyDatabaseCancellable?
        private var state: State
        private var lock = NSRecursiveLock() 
        
        init(
            writer: any DatabaseWriter,
            observation: DatabaseRegionObservation,
            downstream: Downstream)
        {
            state = .waitingForDemand(WaitingForDemand(
                                        downstream: downstream,
                                        writer: writer,
                                        observation: observation))
        }
        
        func request(_ demand: Subscribers.Demand) {
            lock.synchronized {
                switch state {
                case let .waitingForDemand(info):
                    guard demand > 0 else {
                        return
                    }
                    state = .observing(Observing(
                        downstream: info.downstream,
                        writer: info.writer,
                        remainingDemand: demand))
                    cancellable = info.observation.start(
                        in: info.writer,
                        onError: { [weak self] in self?.receive(failure: $0) },
                        onChange: { [weak self] in self?.receive($0) })
                    
                case var .observing(info):
                    info.remainingDemand += demand
                    state = .observing(info)
                    
                case .finished:
                    break
                }
            }
        }
        
        func cancel() {
            lock.synchronized {
                cancellable = nil
                state = .finished
            }
        }
        
        private func receive(_ value: Database) {
            lock.synchronized {
                if case let .observing(info) = state,
                   info.remainingDemand > .none
                {
                    let additionalDemand = info.downstream.receive(value)
                    if case var .observing(info) = state {
                        info.remainingDemand += additionalDemand
                        info.remainingDemand -= 1
                        state = .observing(info)
                    }
                }
            }
        }
        
        private func receive(failure error: Error) {
            lock.synchronized {
                if case let .observing(info) = state {
                    state = .finished
                    info.downstream.receive(completion: .failure(error))
                }
            }
        }
    }
}
#endif
