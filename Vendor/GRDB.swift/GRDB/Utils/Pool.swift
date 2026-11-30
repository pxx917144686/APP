import Dispatch




































final class Pool<T: Sendable>: Sendable {
    private class Item: @unchecked Sendable {
        
        let element: T
        var isAvailable: Bool
        
        init(element: T, isAvailable: Bool) {
            self.element = element
            self.isAvailable = isAvailable
        }
    }
    
    private struct Content {
        var items: [Item]
        
        
        
        
        var createdCount = 0
    }
    
    typealias ElementAndRelease = (element: T, release: @Sendable (PoolCompletion) -> Void)
    
    private let makeElement: @Sendable (Int) throws -> T
    private let contentLock = ReadWriteLock(Content(items: [], createdCount: 0))
    private let itemsSemaphore: DispatchSemaphore 
    private let itemsGroup: DispatchGroup         
    private let barrierQueue: DispatchQueue
    private let barrierActor: DispatchQueueActor
    private let semaphoreWaitingQueue: DispatchQueue 
    private let semaphoreWaitingActor: DispatchQueueActor
    
    
    
    
    
    
    
    
    
    init(
        maximumCount: Int,
        qos: DispatchQoS = .unspecified,
        makeElement: @escaping @Sendable (_ index: Int) throws -> T)
    {
        GRDBPrecondition(maximumCount > 0, "Pool size must be at least 1")
        self.makeElement = makeElement
        self.itemsSemaphore = DispatchSemaphore(value: maximumCount)
        self.itemsGroup = DispatchGroup()
        self.barrierQueue = DispatchQueue(label: "GRDB.Pool.barrier", qos: qos, attributes: [.concurrent])
        self.barrierActor = DispatchQueueActor(queue: barrierQueue, flags: [.barrier])
        self.semaphoreWaitingQueue = DispatchQueue(label: "GRDB.Pool.wait", qos: qos)
        self.semaphoreWaitingActor = DispatchQueueActor(queue: semaphoreWaitingQueue)
    }
    
    
    
    func get() throws -> ElementAndRelease {
        try barrierQueue.sync {
            itemsSemaphore.wait()
            itemsGroup.enter()
            do {
                let item = try contentLock.withLock { content -> Item in
                    if let item = content.items.first(where: \.isAvailable) {
                        item.isAvailable = false
                        return item
                    } else {
                        content.createdCount += 1
                        let element = try makeElement(content.createdCount)
                        let item = Item(element: element, isAvailable: false)
                        content.items.append(item)
                        return item
                    }
                }
                return (element: item.element, release: { self.release(item, completion: $0) })
            } catch {
                itemsSemaphore.signal()
                itemsGroup.leave()
                throw error
            }
        }
    }
    
    
    
    func get() async throws -> ElementAndRelease {
        
        try await semaphoreWaitingActor.execute {
            try self.get()
        }
    }
    
    
    
    
    
    
    
    
    func asyncGet(_ execute: @escaping @Sendable (Result<ElementAndRelease, Error>) -> Void) {
        
        
        
        
        
        
        semaphoreWaitingQueue.async {
            execute(Result { try self.get() })
        }
    }
    
    
    
    func get<U>(block: (T) throws -> U) throws -> U {
        let (element, completion) = try get()
        defer { completion(.reuse) }
        return try block(element)
    }
    
    
    
    func get<U>(block: (T) async throws -> U) async throws -> U {
        let (element, completion) = try await get()
        defer { completion(.reuse) }
        return try await block(element)
    }
    
    private func release(_ item: Item, completion: PoolCompletion) {
        contentLock.withLock { content in
            switch completion {
            case .reuse:
                
                
                item.isAvailable = true
            case .discard:
                
                if let index = content.items.firstIndex(where: { $0 === item }) {
                    content.items.remove(at: index)
                }
            }
        }
        itemsSemaphore.signal()
        itemsGroup.leave()
    }
    
    
    
    func forEach(_ body: (T) throws -> Void) rethrows {
        try contentLock.read { content in
            for item in content.items {
                try body(item.element)
            }
        }
    }
    
    
    
    func removeAll() {
        contentLock.withLock { $0.items.removeAll() }
    }
    
    
    
    func barrier<R>(execute barrier: () throws -> R) rethrows -> R {
        try barrierQueue.sync(flags: [.barrier]) {
            itemsGroup.wait()
            return try barrier()
        }
    }
    
    func barrier<R: Sendable>(
        execute barrier: sending () throws -> sending R
    ) async rethrows -> sending R {
        try await barrierActor.execute {
            itemsGroup.wait()
            return try barrier()
        }
    }
    
    
    
    func asyncBarrier(execute barrier: @escaping @Sendable () -> Void) {
        barrierQueue.async(flags: [.barrier]) {
            self.itemsGroup.wait()
            barrier()
        }
    }
}

enum PoolCompletion {
    
    case reuse
    
    case discard
}
