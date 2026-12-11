import Foundation
import Darwin

final class ManagedFile {
    private let fd: Int32
    private let lock = NSLock()
    private var isClosed = false

    init?(path: String, create: Bool) {
        let flags: Int32 = create ? (O_RDWR | O_CREAT) : O_RDWR
        let descriptor = open(path, flags, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { return nil }
        self.fd = descriptor
    }

    deinit {
        lock.lock()
        if !isClosed {
            Darwin.close(fd)
            isClosed = true
        }
        lock.unlock()
    }

    var size: Int64 {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return 0 }
        let result = lseek(fd, 0, SEEK_END)
        return result > 0 ? Int64(result) : 0
    }

    @discardableResult
    func write(_ data: Data, at offset: Int64) -> Bool {
        guard !data.isEmpty else { return true }
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return false }
        return data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            let count = raw.count
            var written = 0
            while written < count {
                let result = pwrite(fd, base.advanced(by: written), count - written, off_t(offset) + off_t(written))
                if result <= 0 {
                    if errno == EINTR { continue }
                    return false
                }
                written += result
            }
            return true
        }
    }

    @discardableResult
    func truncate(_ size: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return false }
        return ftruncate(fd, off_t(size)) == 0
    }

    func sync() {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return }
        fsync(fd)
    }

    func closeFile() {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return }
        Darwin.close(fd)
        isClosed = true
    }
}
