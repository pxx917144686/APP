


public struct DatabaseBackupProgress: Sendable {
    
    
    
    public let remainingPageCount: Int
    
    
    
    
    public let totalPageCount: Int
    
    
    
    
    public var completedPageCount: Int {
        totalPageCount - remainingPageCount
    }
    
    
    
    
    
    public let isCompleted: Bool
}
