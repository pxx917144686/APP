import AsyncAlgorithms
import Foundation

@MainActor
final class AsyncThrottler<Value: Sendable> {
    private let continuation: AsyncStream<Value>.Continuation
    private let task: Task<Void, Never>

    init(
        interval: Duration = .milliseconds(50),
        handler: @escaping @MainActor (Value) -> Void
    ) {
        let (stream, continuation) = AsyncStream<Value>.makeStream()
        self.continuation = continuation
        self.task = Task { @MainActor in
            for await value in stream._throttle(for: interval, latest: true) {
                handler(value)
            }
        }
    }

    func send(_ value: Value) {
        continuation.yield(value)
    }

    func cancel() {
        continuation.finish()
        task.cancel()
    }
}
