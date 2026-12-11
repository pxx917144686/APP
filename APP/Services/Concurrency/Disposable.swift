import Foundation

protocol Disposable: AnyObject {
    func dispose()
}

final class ActionDisposable: Disposable {
    private let lock = NSLock()
    private var action: (() -> Void)?

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    deinit {
        dispose()
    }

    func dispose() {
        lock.lock()
        let action = self.action
        self.action = nil
        lock.unlock()
        action?()
    }
}

final class CompositeDisposable: Disposable {
    private let lock = NSLock()
    private var isDisposed = false
    private var items: [Disposable] = []

    init() {}

    deinit {
        dispose()
    }

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return items.isEmpty
    }

    func add(_ disposable: Disposable) {
        lock.lock()
        if isDisposed {
            lock.unlock()
            disposable.dispose()
            return
        }
        items.append(disposable)
        lock.unlock()
    }

    func dispose() {
        lock.lock()
        if isDisposed {
            lock.unlock()
            return
        }
        isDisposed = true
        let targets = items
        items.removeAll()
        lock.unlock()
        for target in targets {
            target.dispose()
        }
    }
}

extension CompositeDisposable {
    func add(_ action: @escaping () -> Void) {
        add(ActionDisposable(action))
    }

    func add(task: URLSessionTask) {
        add(ActionDisposable { task.cancel() })
    }

    func add(timer: DispatchSourceTimer) {
        add(ActionDisposable {
            timer.cancel()
        })
    }

    func add(fileHandle: FileHandle) {
        add(ActionDisposable { try? fileHandle.close() })
    }

    func add(observer: Any, name: NSNotification.Name) {
        add(ActionDisposable {
            NotificationCenter.default.removeObserver(observer, name: name, object: nil)
        })
    }
}
