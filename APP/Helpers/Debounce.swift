import Foundation
import Combine

@MainActor
final class Debounce: ObservableObject {
    private let delay: TimeInterval
    private var task: Task<Void, Never>?

    init(delay: TimeInterval = 0.1) {
        self.delay = max(0, delay)
    }

    func execute(_ action: @escaping () -> Void) {
        task?.cancel()
        task = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            action()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    func invalidate() {
        cancel()
    }
}
