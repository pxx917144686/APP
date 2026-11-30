import Foundation



















final class ValueConcurrentObserver<Reducer, Scheduler>: @unchecked Sendable
where Reducer: ValueReducer,
      Scheduler: ValueObservationScheduler
{
    
    
    
    
    
    private let scheduler: Scheduler
    
    
    private let trackingMode: ValueObservationTrackingMode
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    private struct DatabaseAccess {
        
        let dbPool: DatabasePool
        
        
        private let fetcher: Reducer.Fetcher
        
        init(dbPool: DatabasePool, fetcher: Reducer.Fetcher) {
            self.dbPool = dbPool
            self.fetcher = fetcher
        }
        
        func fetch(_ db: Database) throws -> Reducer.Fetcher.Value {
            try db.isolated(readOnly: true) {
                try fetcher.fetch(db)
            }
        }
        
        func fetchRecordingObservedRegion(_ db: Database) throws -> (Reducer.Fetcher.Value, DatabaseRegion) {
            var region = DatabaseRegion()
            let fetchedValue = try db.isolated(readOnly: true) {
                try db.recordingSelection(&region) {
                    try fetcher.fetch(db)
                }
            }
            return try (fetchedValue, region.observableRegion(db))
        }
    }
    
    
    enum FetchingState {
        
        case idle
        
        
        case fetching
        
        
        
        case fetchingAndNeedsFetch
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
    
    
    private let fetchingStateMutex = Mutex(FetchingState.idle)
    
    
    
    private var observationState = ObservationState.notObserving
    
    
    private var reducer: Reducer
    
    init(
        dbPool: DatabasePool,
        scheduler: Scheduler,
        trackingMode: ValueObservationTrackingMode,
        reducer: Reducer,
        events: ValueObservationEvents,
        onChange: @escaping @Sendable (Reducer.Value) -> Void)
    {
        
        self.scheduler = scheduler
        self.trackingMode = trackingMode
        
        
        self.databaseAccess = DatabaseAccess(
            dbPool: dbPool,
            
            
            fetcher: reducer._makeFetcher())
        self.notificationCallbacks = NotificationCallbacks(events: events, onChange: onChange)
        self.reducer = reducer
        self.reduceQueue = DispatchQueue(
            label: dbPool.configuration.identifier(
                defaultLabel: "GRDB",
                purpose: "ValueObservation"),
            qos: dbPool.configuration.readQoS)
    }
}












































extension ValueConcurrentObserver {
    
    func start() -> AnyDatabaseCancellable {
        let (notificationCallbacks, databaseAccess) = lock.synchronized {
            (self.notificationCallbacks, self.databaseAccess)
        }
        guard let notificationCallbacks, let databaseAccess else {
            
            
            fatalError("can't start a cancelled or failed observation")
        }
        
        if scheduler.immediateInitialValue() {
            do {
                
                let initialValue = try syncStart(from: databaseAccess)
                
                
                
                notificationCallbacks.onChange(initialValue)
            } catch {
                
                
                notificationCallbacks.events.didFail?(error)
                
                
                return AnyDatabaseCancellable {  }
            }
        } else {
            
            asyncStart(from: databaseAccess)
        }
        
        
        
        
        
        return AnyDatabaseCancellable(self)
    }
    
    private func startObservation(_ writerDB: Database, observedRegion: DatabaseRegion) {
        observationState.region = observedRegion
        assert(observationState.isModified == false)
        writerDB.add(transactionObserver: self, extent: .observerLifetime)
    }
}

#if SQLITE_ENABLE_SNAPSHOT && !SQLITE_DISABLE_SNAPSHOT
extension ValueConcurrentObserver {
    
    
    
    private func syncStart(from databaseAccess: DatabaseAccess) throws -> Reducer.Value {
        
        
        
        
        
        
        
        
        let initialFetchTransaction: WALSnapshotTransaction
        do {
            initialFetchTransaction = try databaseAccess.dbPool.walSnapshotTransaction()
        } catch DatabaseError.SQLITE_ERROR {
            
            
            
            
            return try syncStartWithoutWALSnapshot(from: databaseAccess)
        }
        
        let fetchedValue: Reducer.Fetcher.Value
        let initialRegion: DatabaseRegion
        (fetchedValue, initialRegion) = try initialFetchTransaction.read { db in
            switch trackingMode {
            case let .constantRegion(regions):
                let fetchedValue = try databaseAccess.fetch(db)
                let region = try DatabaseRegion.union(regions)(db)
                let initialRegion = try region.observableRegion(db)
                return (fetchedValue, initialRegion)
                
            case .constantRegionRecordedFromSelection,
                    .nonConstantRegionRecordedFromSelection:
                let (fetchedValue, initialRegion) = try databaseAccess.fetchRecordingObservedRegion(db)
                return (fetchedValue, initialRegion)
            }
        }
        
        
        let initialValue = try reduceQueue.sync {
            guard let initialValue = try reducer._value(fetchedValue) else {
                fatalError("Broken contract: reducer has no initial value")
            }
            return initialValue
        }
        
        
        asyncStartObservation(
            from: databaseAccess,
            initialFetchTransaction: initialFetchTransaction,
            initialRegion: initialRegion)
        
        return initialValue
    }
    
    
    
    
    private func asyncStart(from databaseAccess: DatabaseAccess) {
        
        
        
        
        
        
        
        
        databaseAccess.dbPool.asyncWALSnapshotTransaction { result in
            let (isNotifying, databaseAccess) = self.lock.synchronized {
                (self.notificationCallbacks != nil, self.databaseAccess)
            }
            guard isNotifying, let databaseAccess else { return  }
            
            do {
                let initialFetchTransaction = try result.get()
                
                
                initialFetchTransaction.asyncRead { dbResult in
                    do {
                        
                        nonisolated(unsafe) let fetchedValue: Reducer.Fetcher.Value
                        let initialRegion: DatabaseRegion
                        let db = try dbResult.get()
                        
                        switch self.trackingMode {
                        case let .constantRegion(regions):
                            fetchedValue = try databaseAccess.fetch(db)
                            let region = try DatabaseRegion.union(regions)(db)
                            initialRegion = try region.observableRegion(db)
                            
                        case .constantRegionRecordedFromSelection,
                                .nonConstantRegionRecordedFromSelection:
                            (fetchedValue, initialRegion) = try databaseAccess.fetchRecordingObservedRegion(db)
                        }
                        
                        
                        
                        
                        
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
                                self.notifyError(error)
                            }
                        }
                        
                        
                        self.asyncStartObservation(
                            from: databaseAccess,
                            initialFetchTransaction: initialFetchTransaction,
                            initialRegion: initialRegion)
                    } catch {
                        self.notifyError(error)
                    }
                }
            } catch DatabaseError.SQLITE_ERROR {
                
                
                
                
                self.asyncStartWithoutWALSnapshot(from: databaseAccess)
            } catch {
                self.notifyError(error)
            }
        }
    }
    
    private func asyncStartObservation(
        from databaseAccess: DatabaseAccess,
        initialFetchTransaction: WALSnapshotTransaction,
        initialRegion: DatabaseRegion)
    {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        databaseAccess.dbPool.asyncWriteWithoutTransaction { writerDB in
            let events = self.lock.synchronized { self.notificationCallbacks?.events }
            guard let events else { return  }
            
            do {
                var observedRegion = initialRegion
                
                try writerDB.isolated(readOnly: true) {
                    
                    let isModified: Bool
                    if let currentWALSnapshot = try? WALSnapshot(writerDB) {
                        let ordering = initialFetchTransaction.walSnapshot.compare(currentWALSnapshot)
                        
                        
                        
                        
                        
                        
                        
                        
                        isModified = ordering != 0
                    } else {
                        
                        isModified = true
                    }
                    
                    
                    
                    initialFetchTransaction.close()
                    
                    if isModified {
                        events.databaseDidChange?()
                        
                        
                        
                        nonisolated(unsafe) let fetchedValue: Reducer.Fetcher.Value
                        
                        switch self.trackingMode {
                        case .constantRegion:
                            fetchedValue = try databaseAccess.fetch(writerDB)
                            events.willTrackRegion?(initialRegion)
                            self.startObservation(writerDB, observedRegion: initialRegion)
                            
                        case .constantRegionRecordedFromSelection,
                                .nonConstantRegionRecordedFromSelection:
                            (fetchedValue, observedRegion) = try databaseAccess.fetchRecordingObservedRegion(writerDB)
                            events.willTrackRegion?(observedRegion)
                            self.startObservation(writerDB, observedRegion: observedRegion)
                        }
                        
                        
                        
                        
                        
                        
                        
                        
                        self.reduceQueue.async {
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
                                let dbPool = self.lock.synchronized { self.databaseAccess?.dbPool }
                                dbPool?.asyncWriteWithoutTransaction { writerDB in
                                    self.stopDatabaseObservation(writerDB)
                                }
                                self.notifyError(error)
                            }
                        }
                    } else {
                        events.willTrackRegion?(initialRegion)
                        self.startObservation(writerDB, observedRegion: initialRegion)
                    }
                }
            } catch {
                self.notifyError(error)
            }
        }
    }
}
#else
extension ValueConcurrentObserver {
    private func syncStart(from databaseAccess: DatabaseAccess) throws -> Reducer.Value {
        try syncStartWithoutWALSnapshot(from: databaseAccess)
    }
    
    private func asyncStart(from databaseAccess: DatabaseAccess) {
        asyncStartWithoutWALSnapshot(from: databaseAccess)
    }
}
#endif

extension ValueConcurrentObserver {
    
    
    
    private func syncStartWithoutWALSnapshot(from databaseAccess: DatabaseAccess) throws -> Reducer.Value {
        
        
        
        
        let fetchedValue: Reducer.Fetcher.Value
        let initialRegion: DatabaseRegion
        (fetchedValue, initialRegion) = try databaseAccess.dbPool.read { db in
            switch trackingMode {
            case let .constantRegion(regions):
                let fetchedValue = try databaseAccess.fetch(db)
                let region = try DatabaseRegion.union(regions)(db)
                let initialRegion = try region.observableRegion(db)
                return (fetchedValue, initialRegion)
                
            case .constantRegionRecordedFromSelection,
                    .nonConstantRegionRecordedFromSelection:
                let (fetchedValue, initialRegion) = try databaseAccess.fetchRecordingObservedRegion(db)
                return (fetchedValue, initialRegion)
            }
        }
        
        
        let initialValue = try reduceQueue.sync {
            guard let initialValue = try reducer._value(fetchedValue) else {
                fatalError("Broken contract: reducer has no initial value")
            }
            return initialValue
        }
        
        
        asyncStartObservationWithoutWALSnapshot(
            from: databaseAccess,
            initialRegion: initialRegion)
        
        return initialValue
    }
    
    
    
    
    private func asyncStartWithoutWALSnapshot(from databaseAccess: DatabaseAccess) {
        
        
        
        
        databaseAccess.dbPool.asyncRead { dbResult in
            let isNotifying = self.lock.synchronized { self.notificationCallbacks != nil }
            guard isNotifying else { return  }
            
            do {
                
                
                nonisolated(unsafe) let fetchedValue: Reducer.Fetcher.Value
                let initialRegion: DatabaseRegion
                let db = try dbResult.get()
                switch self.trackingMode {
                case let .constantRegion(regions):
                    fetchedValue = try databaseAccess.fetch(db)
                    let region = try DatabaseRegion.union(regions)(db)
                    initialRegion = try region.observableRegion(db)
                    
                case .constantRegionRecordedFromSelection,
                        .nonConstantRegionRecordedFromSelection:
                    (fetchedValue, initialRegion) = try databaseAccess.fetchRecordingObservedRegion(db)
                }
                
                
                
                
                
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
                        self.notifyError(error)
                    }
                }
                
                
                self.asyncStartObservationWithoutWALSnapshot(
                    from: databaseAccess,
                    initialRegion: initialRegion)
            } catch {
                self.notifyError(error)
            }
        }
    }
    
    private func asyncStartObservationWithoutWALSnapshot(
        from databaseAccess: DatabaseAccess,
        initialRegion: DatabaseRegion)
    {
        databaseAccess.dbPool.asyncWriteWithoutTransaction { writerDB in
            let events = self.lock.synchronized { self.notificationCallbacks?.events }
            guard let events else { return  }
            events.databaseDidChange?()
            
            do {
                try writerDB.isolated(readOnly: true) {
                    
                    
                    nonisolated(unsafe) let fetchedValue: Reducer.Fetcher.Value
                    let observedRegion: DatabaseRegion
                    switch self.trackingMode {
                    case .constantRegion:
                        fetchedValue = try databaseAccess.fetch(writerDB)
                        observedRegion = initialRegion
                        events.willTrackRegion?(initialRegion)
                        self.startObservation(writerDB, observedRegion: initialRegion)
                        
                    case .constantRegionRecordedFromSelection,
                            .nonConstantRegionRecordedFromSelection:
                        (fetchedValue, observedRegion) = try databaseAccess.fetchRecordingObservedRegion(writerDB)
                        events.willTrackRegion?(observedRegion)
                        self.startObservation(writerDB, observedRegion: observedRegion)
                    }
                    
                    
                    
                    
                    
                    
                    
                    
                    self.reduceQueue.async {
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
                            let dbPool = self.lock.synchronized { self.databaseAccess?.dbPool }
                            dbPool?.asyncWriteWithoutTransaction { writerDB in
                                self.stopDatabaseObservation(writerDB)
                            }
                            self.notifyError(error)
                        }
                    }
                }
            } catch {
                self.notifyError(error)
            }
        }
    }
}



extension ValueConcurrentObserver: TransactionObserver {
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
    
    func databaseDidCommit(_ writerDB: Database) {
        
        guard observationState.isModified else { return }
        
        
        observationState.isModified = false
        
        
        
        let (events, databaseAccess) = lock.synchronized {
            (notificationCallbacks?.events, self.databaseAccess)
        }
        guard let events, let databaseAccess else { return  }
        
        events.databaseDidChange?()
        
        
        switch trackingMode {
        case .constantRegion, .constantRegionRecordedFromSelection:
            setNeedsFetching(databaseAccess: databaseAccess)
            
        case .nonConstantRegionRecordedFromSelection:
            
            
            
            
            
            
            
            
            
            
            
            
            
            
            do {
                let (fetchedValue, observedRegion) = try databaseAccess.fetchRecordingObservedRegion(writerDB)
                
                
                if let willTrackRegion = events.willTrackRegion, observedRegion != observationState.region {
                    willTrackRegion(observedRegion)
                }
                
                observationState.region = observedRegion
                reduce(.success(fetchedValue))
            } catch {
                stopDatabaseObservation(writerDB)
                notifyError(error)
            }
        }
    }
    
    private func setNeedsFetching(databaseAccess: DatabaseAccess) {
        fetchingStateMutex.withLock { state in
            switch state {
            case .idle:
                state = .fetching
                asyncFetch(databaseAccess: databaseAccess)
                
            case .fetching:
                state = .fetchingAndNeedsFetch
                
            case .fetchingAndNeedsFetch:
                break
            }
        }
    }
    
    private func asyncFetch(databaseAccess: DatabaseAccess) {
        databaseAccess.dbPool.asyncRead { [self] dbResult in
            let isNotifying = lock.synchronized { self.notificationCallbacks != nil }
            guard isNotifying else { return  }
            
            let fetchResult = dbResult.flatMap { db in
                Result { try databaseAccess.fetch(db) }
            }
            
            reduce(fetchResult)
            
            fetchingStateMutex.withLock { state in
                switch state {
                case .idle:
                    
                    preconditionFailure()
                    
                case .fetching:
                    state = .idle
                    
                case .fetchingAndNeedsFetch:
                    state = .fetching
                    asyncFetch(databaseAccess: databaseAccess)
                }
            }
        }
    }
    
    private func reduce(_ fetchResult: Result<Reducer.Fetcher.Value, Error>) {
        
        nonisolated(unsafe) let fetchResult = fetchResult
        
        reduceQueue.async {
            do {
                let fetchedValue = try fetchResult.get()
                
                let isNotifying = self.lock.synchronized { self.notificationCallbacks != nil }
                guard isNotifying else { return  }
                
                let value = try self.reducer._value(fetchedValue)
                
                
                if let value {
                    self.scheduler.schedule {
                        let onChange = self.lock.synchronized { self.notificationCallbacks?.onChange }
                        guard let onChange else { return  }
                        onChange(value)
                    }
                }
            } catch {
                let dbPool = self.lock.synchronized { self.databaseAccess?.dbPool }
                dbPool?.asyncWriteWithoutTransaction { writerDB in
                    self.stopDatabaseObservation(writerDB)
                }
                self.notifyError(error)
            }
        }
    }
    
    func databaseDidRollback(_ db: Database) {
        
        observationState.isModified = false
    }
}



extension ValueConcurrentObserver: DatabaseCancellable {
    func cancel() {
        
        let (events, dbPool): (ValueObservationEvents?, DatabasePool?) = lock.synchronized {
            let events = notificationCallbacks?.events
            
            
            notificationCallbacks = nil
            return (events, databaseAccess?.dbPool)
        }
        
        guard let events else { return  }
        events.didCancel?()
        
        
        
        
        guard let dbPool else { return  }
        dbPool.asyncWriteWithoutTransaction { db in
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
    
    private func stopDatabaseObservation(_ writerDB: Database) {
        writerDB.remove(transactionObserver: self)
        observationState = .notObserving
        lock.synchronized {
            databaseAccess = nil
        }
    }
}
