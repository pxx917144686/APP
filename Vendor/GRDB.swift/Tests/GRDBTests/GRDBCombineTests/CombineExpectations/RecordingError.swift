#if canImport(Combine)
import Foundation


public enum RecordingError: Error {
    
    case notCompleted
    
    
    
    case notEnoughElements
    
    
    
    case tooManyElements
}

extension RecordingError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notCompleted:
            return "RecordingError.notCompleted"
        case .notEnoughElements:
            return "RecordingError.notEnoughElements"
        case .tooManyElements:
            return "RecordingError.tooManyElements"
        }
    }
}
#endif
