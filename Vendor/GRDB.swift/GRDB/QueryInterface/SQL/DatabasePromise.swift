






















struct DatabasePromise<T> {
    
    let resolve: @Sendable (Database) throws -> T
    
    
    init(value: T) where T: Sendable {
        self.resolve = { _ in value }
    }
    
    
    init(_ resolve: @escaping @Sendable (Database) throws -> T) {
        self.resolve = resolve
    }
    
    
    func map<U>(_ transform: @escaping @Sendable (T) throws -> U) -> DatabasePromise<U> {
        DatabasePromise<U> { db in
            try transform(resolve(db))
        }
    }
}

extension DatabasePromise: CustomStringConvertible {
    var description: String {
        "DatabasePromise<\(T.self)>"
    }
}
