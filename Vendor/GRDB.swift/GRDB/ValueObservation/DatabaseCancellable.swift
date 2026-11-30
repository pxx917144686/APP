






public protocol DatabaseCancellable: Sendable {
    
    func cancel()
}






public final class AnyDatabaseCancellable: DatabaseCancellable {
    private let cancelMutex: Mutex<(@Sendable () -> Void)?>
    
    var isCancelled: Bool {
        cancelMutex.withLock { $0 == nil }
    }
    
    convenience init() {
        self.init(cancel: { })
    }
    
    
    public init(cancel: @escaping @Sendable () -> Void) {
        cancelMutex = Mutex(cancel)
    }
    
    
    public convenience init(_ base: some DatabaseCancellable) {
        self.init {
            base.cancel()
        }
    }
    
    deinit {
        cancel()
    }
    
    public func cancel() {
        let cancel = cancelMutex.withLock {
            let cancel = $0
            $0 = nil
            return cancel
        }
        cancel?()
    }
}
