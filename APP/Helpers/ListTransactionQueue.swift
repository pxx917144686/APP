import Foundation

final class ListTransactionQueue {
    typealias Transaction = (@escaping () -> Void) -> Void

    private var transactions: [Transaction] = []
    private var running = false

    var onCompleted: () -> Void = {}

    func add(_ transaction: @escaping Transaction) {
        transactions.append(transaction)
        guard !running else { return }
        startNext()
    }

    private func startNext() {
        guard let next = transactions.first else {
            running = false
            return
        }
        running = true
        next { [weak self] in
            guard let self else { return }
            if Thread.isMainThread {
                self.finish()
            } else {
                DispatchQueue.main.async { self.finish() }
            }
        }
    }

    private func finish() {
        if !transactions.isEmpty {
            transactions.removeFirst()
        }
        onCompleted()
        if transactions.isEmpty {
            running = false
        } else {
            startNext()
        }
    }
}
