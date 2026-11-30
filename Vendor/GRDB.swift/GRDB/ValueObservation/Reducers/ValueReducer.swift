












public protocol _ValueReducer: GRDBSendableMetatype {
    
    associatedtype Fetcher: _ValueReducerFetcher
    
    
    associatedtype Value: Sendable
    
    
    
    
    func _makeFetcher() -> Fetcher
    
    
    
    
    
    
    
    
    
    
    
    
    
    mutating func _value(_ fetched: Fetcher.Value) throws -> Value?
}

public protocol _ValueReducerFetcher: Sendable {
    
    associatedtype Value
    
    func fetch(_ db: Database) throws -> Value
}














public protocol ValueReducer: _ValueReducer { }


public enum ValueReducers { }
