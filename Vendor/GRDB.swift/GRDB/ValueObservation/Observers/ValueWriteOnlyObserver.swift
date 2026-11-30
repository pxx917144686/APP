import Foundation



















final class ValueWriteOnlyObserver<Writer, Reducer, Scheduler>: @unchecked Sendable
where Writer: DatabaseWriter,
      Reducer: ValueReducer,
      Scheduler: ValueObservationScheduler
{
    
    
    
    
    
    private let scheduler: Scheduler
    
    
    private let trackingMode: ValueObservationTrackingMode
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    private struct DatabaseAccess {
        
        let writer: Writer
        
        
        private let readOnly: Bool
        
        
        private let fetcher: Reducer.Fetcher
        
        init(writer: Writer, readOnly: Bool, fetcher: Reducer.Fetcher) {
            self.writer = writer
            self.readOnly = readOnly
            self.fetcher = fetcher
        }
        
        func fetch(_ db: Database) throws -> Reducer.Fetcher.Value {
            try db.isolated(readOnly: readOnly) {
                try fetcher.fetch(db)
            }
        }
        
        func fetchRecordingObservedRegion(_ db: Database) throws -> (Reducer.Fetcher.Value, DatabaseRegion) {
            var region = DatabaseRegion()
            let fetchedValue = try db.isolated(readOnly: readOnly) {
                try db.recordingSelection(&region) {
                    try fetcher.fetch(db)
                }
            }
            return try (fetchedValue, region.observableRegion(db))
        }
    }
    
    
    private struct NotificationCallbacks {
        let events: ValueObservationEvents
        let onChange: (Reducer.Value) -> Void
    }
    
    
    private struct ObservationState {
        var region: DatabaseRegion?
        var isModified = false
        
        static var notObserving: Self { .init(region: nil, isModified: false) }
    }
    
    
    private let lock = NSLock()
    
    
    
    private let reduceQueue: DispatchQueue
    
    
    private var databaseAccess: DatabaseAccess?
    
    
    private var notificationCallbacks: NotificationCallbacks?
    
    
    
    private var observationState = ObservationState.notObserving
    
    
    private var reducer: Reducer
    
    init(
        writer: Writer,
        scheduler: Scheduler,
        readOnly: Bool,
        trackingMode: ValueObservationTrackingMode,
        reducer: Reducer,
        events: ValueObservationEvents,
        onChange: @escaping @Sendable (Reducer.Value) -> Void)
    {
        
        self.scheduler = scheduler
        self.trackingMode = trackingMode
        
        
        self.databaseAccess = DatabaseAccess(
            writer: writer,
            readOnly: readOnly,
            
            
            fetcher: reducer._makeFetcher())
        self.notificationCallbacks = NotificationCallbacks(events: events, onChange: onChange)
        self.reducer = reducer
        self.reduceQueue = DispatchQueue(
            label: writer.configuration.identifier(
                defaultLabel: "GRDB",
                purpose: "ValueObservation"),
            qos: writer.configuration.readQoS)
    }
}



extension ValueWriteOnlyObserver {
    
    func start() -> AnyDatabaseCancellable {
        let (notificationCallbacks, writer) = lock.synchronized {
            (self.notificationCallbacks, self.databaseAccess?.writer)
        }
        guard let notificationCallbacks, let writer else {
            
            
            fatalError("can't start a cancelled or failed observation")
        }
        
        if scheduler.immediateInitialValue() {
            do {
                
                let initialValue = try syncStart(from: writer)
                
                
                
                notificationCallbacks.onChange(initialValue)
            } catch {
                
                
                notificationCallbacks.events.didFail?(error)
                
                
                return AnyDatabaseCancellable {  }
            }
        } else {
            
            asyncStart(from: writer)
        }
        
        
        
        
        
        return AnyDatabaseCancellable(self)
    }
    
    
    
    
    private func syncStart(from writer: Writer) throws -> Reducer.Value {
        
        
        
        
        
        try writer.unsafeReentrantWrite { db in
            
            guard let fetchedValue = try fetchAndStartObservation(db) else {
                
                
                fatalError("can't start a cancelled or failed observation")
            }
            
            
            return try reduceQueue.sync {
                guard let initialValue = try reducer._value(fetchedValue) else {
                    fatalError("Broken contract: reducer has no initial value")
                }
                
                return initialValue
            }
        }
    }
    
    
    
    
    private func asyncStart(from writer: Writer) {
        
        
        writer.asyncWriteWithoutTransaction { db in
            do {
                
                guard let _fetchedValue = try self.fetchAndStartObservation(db) else {
                    return 
                }
                
                nonisolated(unsafe) let fetchedValue = _fetchedValue
                
                
                
                
                
                
                
                
                self.reduceQueue.async {
                    let isNotifying = self.lock.synchronized { self.notificationCallbacks != nil }
                    guard isNotifying else { return  }
                    
                    do {
                        guard let initialValue = try self.reducer._value(fetchedValue) else {
                            fatalError("Broken contract: reducer has no initial value")
                        }
                        
                        
                        self.scheduler.schedule {
                            let onChange = self.lock.synchronized { self.notificationCallbacks?.onChange }
                            guard let onChange else { return  }
                            onChange(initialValue)
                        }
                    } catch {
                        let writer = self.lock.synchronized { self.databaseAccess?.writer }
                        writer?.asyncWriteWithoutTransaction { db in
                            self.stopDatabaseObservation(db)
                        }
                        self.notifyError(error)
                    }
                }
            } catch {
                self.stopDatabaseObservation(db)
                self.notifyError(error)
            }
        }
    }
    
    
    
    
    
    
    
    
    
    private func fetchAndStartObservation(_ db: Database) throws -> Reducer.Fetcher.Value? {
        let (events, databaseAccess) = lock.synchronized {
            (notificationCallbacks?.events, self.databaseAccess)
        }
        guard let events, let databaseAccess else {
            return nil 
        }
        
        switch trackingMode {
        case let .constantRegion(regions):
            let fetchedValue = try databaseAccess.fetch(db)
            let region = try DatabaseRegion.union(regions)(db)
            let observedRegion = try region.observableRegion(db)
            events.willTrackRegion?(observedRegion)
            startObservation(db, observedRegion: observedRegion)
            return fetchedValue
            
        case .constantRegionRecordedFromSelection,
                .nonConstantRegionRecordedFromSelection:
            let (fetchedValue, observedRegion) = try databaseAccess.fetchRecordingObservedRegion(db)
            events.willTrackRegion?(observedRegion)
            startObservation(db, observedRegion: observedRegion)
            return fetchedValue
        }
    }
    
    private func startObservation(_ db: Database, observedRegion: DatabaseRegion) {
        observationState.region = observedRegion
        assert(observationState.isModified == false)
        db.add(transactionObserver: self, extent: .observerLifetime)
    }
}



extension ValueWriteOnlyObserver: TransactionObserver {
    func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool {
        if let region = observationState.region {
            return region.isModified(byEventsOfKind: eventKind)
        } else {
            return false
        }
    }
    
    func databaseDidChange() {
        
        observationState.isModified = true
        
        stopObservingDatabaseChangesUntilNextTransaction()
    }
    
    func databaseDidChange(with event: DatabaseEvent) {
        if let region = observationState.region, region.isModified(by: event) {
            
            observationState.isModified = true
            
            stopObservingDatabaseChangesUntilNextTransaction()
        }
    }
    
    func databaseDidCommit(_ db: Database) {
        
        guard observationState.isModified else { return }
        
        
        observationState.isModified = false
        
        
        
        let (events, databaseAccess) = lock.synchronized {
            (notificationCallbacks?.events, self.databaseAccess)
        }
        guard let events, let databaseAccess else { return  }
        
        
        events.databaseDidChange?()
        
        do {
            
            
            nonisolated(unsafe) let fetchedValue: Reducer.Fetcher.Value
            
            switch trackingMode {
            case .constantRegion, .constantRegionRecordedFromSelection:
                
                fetchedValue = try databaseAccess.fetch(db)
            case .nonConstantRegionRecordedFromSelection:
                
                let (value, observedRegion) = try databaseAccess.fetchRecordingObservedRegion(db)
                fetchedValue = value
                
                
                if let willTrackRegion = events.willTrackRegion, observedRegion != observationState.region {
                    willTrackRegion(observedRegion)
                }
                
                observationState.region = observedRegion
            }
            
            
            
            
            
            
            
            
            reduceQueue.async {
                let isNotifying = self.lock.synchronized { self.notificationCallbacks != nil }
                guard isNotifying else { return  }
                
                do {
                    let value = try self.reducer._value(fetchedValue)
                    
                    
                    if let value {
                        self.scheduler.schedule {
                            let onChange = self.lock.synchronized { self.notificationCallbacks?.onChange }
                            guard let onChange else { return  }
                            onChange(value)
                        }
                    }
                } catch {
                    let writer = self.lock.synchronized { self.databaseAccess?.writer }
                    writer?.asyncWriteWithoutTransaction { db in
                        self.stopDatabaseObservation(db)
                    }
                    self.notifyError(error)
                }
            }
        } catch {
            stopDatabaseObservation(db)
            notifyError(error)
        }
    }
    
    func databaseDidRollback(_ db: Database) {
        
        observationState.isModified = false
    }
}



extension ValueWriteOnlyObserver: DatabaseCancellable {
    func cancel() {
        
        let (events, writer) = lock.synchronized {
            let events = notificationCallbacks?.events
            
            
            notificationCallbacks = nil
            return (events, databaseAccess?.writer)
        }
        
        guard let events else { return  }
        events.didCancel?()
        
        
        
        
        guard let writer else { return  }
        writer.asyncWriteWithoutTransaction { db in
            self.stopDatabaseObservation(db)
        }
    }
    
    func notifyError(_ error: Error) {
        scheduler.schedule {
            let events = self.lock.synchronized {
                let events = self.notificationCallbacks?.events
                self.notificationCallbacks = nil
                return events
            }
            guard let events else { return  }
            events.didFail?(error)
        }
    }
    
    private func stopDatabaseObservation(_ db: Database) {
        db.remove(transactionObserver: self)
        observationState = .notObserving
        lock.synchronized {
            databaseAccess = nil
        }
    }
}
