
















protocol Refinable { }

extension Refinable {
    
    
    
    
    
    
    
    
    
    
    func with(_ update: (inout Self) throws -> Void) rethrows -> Self {
        var result = self
        try update(&result)
        return result
    }
}
