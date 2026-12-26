import Foundation

final class MisterDownloader {
    static let shared = MisterDownloader()

    private init() {
        let path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("mdm-panic.log").path
        path.withCString { mdm_install_panic_hook($0) }
    }

    private final class Callback {
        let id: String
        let destination: URL
        let onProgress: (Int64, Int64, Int) -> Void
        let onFinish: (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void
        let startedAt = Date()

        init(id: String,
             destination: URL,
             onProgress: @escaping (Int64, Int64, Int) -> Void,
             onFinish: @escaping (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void) {
            self.id = id
            self.destination = destination
            self.onProgress = onProgress
            self.onFinish = onFinish
        }
    }

    private var engines: [String: UnsafeMutableRawPointer] = [:]
    private var tfSessions: [String: TFSession] = [:]
    private let lock = NSLock()

    private final class TFSession: @unchecked Sendable {
        let id: String
        let destination: URL
        let connections: Int
        let allowsSystemProxy: Bool
        var url: URL
        var onProgress: (Int64, Int64, Int) -> Void
        var onFinish: (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void
        var paused = false
        var cancelled = false

        init(id: String, destination: URL, connections: Int, url: URL, allowsSystemProxy: Bool,
             onProgress: @escaping (Int64, Int64, Int) -> Void,
             onFinish: @escaping (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void) {
            self.id = id
            self.destination = destination
            self.connections = connections
            self.url = url
            self.allowsSystemProxy = allowsSystemProxy
            self.onProgress = onProgress
            self.onFinish = onFinish
        }

        func route(_ result: Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) {
            if case .failure(let error) = result {
                let ns = error as NSError
                if paused, ns.domain == "MisterDownloader", ns.code == -2 { return }
            }
            onFinish(result)
        }
    }

    @discardableResult
    func startTF(downloadId: String, url: URL, tempFileURL: URL, maxConnections: Int,
                 allowsSystemProxy: Bool,
                 onProgress: @escaping (Int64, Int64, Int) -> Void,
                 onFinish: @escaping (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void) -> Bool {
        lock.lock()
        if let stale = tfSessions.first(where: { $0.value.destination == tempFileURL && $0.key != downloadId }) {
            tfSessions.removeValue(forKey: stale.key)
        }
        let session: TFSession
        if let existing = tfSessions[downloadId] {
            existing.url = url
            existing.onProgress = onProgress
            existing.onFinish = onFinish
            session = existing
        } else {
            session = TFSession(id: downloadId, destination: tempFileURL, connections: maxConnections,
                                url: url, allowsSystemProxy: allowsSystemProxy,
                                onProgress: onProgress, onFinish: onFinish)
            tfSessions[downloadId] = session
        }
        let alive = engines[downloadId] != nil
        lock.unlock()
        if alive { return true }
        return spawnTF(session: session)
    }

    private func spawnTF(session: TFSession) -> Bool {
        let box = Callback(
            id: session.id,
            destination: session.destination,
            onProgress: { [session] bytes, total, connections in
                session.onProgress(bytes, total, connections)
            },
            onFinish: { [session] result in
                session.route(result)
            }
        )
        let ctx = Unmanaged.passRetained(box).toOpaque()
        DiagnosticsLog.log("mister start \(session.id) host=\(session.url.host ?? "-") conns=\(session.connections) tf proxy=\(session.allowsSystemProxy)")

        let progress: mdm_progress_cb = { raw, downloaded, total, active in
            guard let raw else { return }
            let box = Unmanaged<Callback>.fromOpaque(raw).takeUnretainedValue()
            box.onProgress(Int64(downloaded), Int64(total), Int(active))
        }
        let done: mdm_done_cb = { raw, status, message in
            guard let raw else { return }
            let box = Unmanaged<Callback>.fromOpaque(raw).takeRetainedValue()
            let seconds = Date().timeIntervalSince(box.startedAt)
            DiagnosticsLog.log(String(format: "mister done %@ status=%d %.1fs", box.id, status, seconds))
            if status == 0 {
                mdm_discard_state(box.destination.path)
                let size = (try? FileManager.default.attributesOfItem(atPath: box.destination.path)[.size] as? NSNumber)?.int64Value ?? 0
                box.onFinish(.success((box.destination, size)))
            } else if status == 2 {
                box.onFinish(.failure(.networkError(NSError(
                    domain: "MisterDownloader", code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "已取消"]))))
            } else {
                let text = message.map { String(cString: $0) } ?? "下载失败"
                box.onFinish(.failure(.networkError(NSError(
                    domain: "MisterDownloader", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: text]))))
            }
            DispatchQueue.global(qos: .utility).async {
                MisterDownloader.shared.release(downloadId: box.id)
            }
        }

        let handle: UnsafeMutableRawPointer? = session.url.absoluteString.withCString { urlPtr in
            session.destination.path.withCString { destPtr in
                mdm_start_resumable(urlPtr, destPtr, UInt32(max(1, min(32, session.connections))), 0,
                                    session.allowsSystemProxy ? 1 : 0, progress, done, ctx)
            }
        }
        guard let handle else { return false }
        lock.lock()
        engines[session.id] = handle
        lock.unlock()
        return true
    }

    func pauseTF(downloadId: String) {
        lock.lock()
        let session = tfSessions[downloadId]
        session?.paused = true
        let handle = engines[downloadId]
        if let handle { mdm_cancel(handle) }
        lock.unlock()
    }

    func resumeTF(downloadId: String) {
        lock.lock()
        let session = tfSessions[downloadId]
        session?.paused = false
        let alive = engines[downloadId] != nil
        lock.unlock()
        guard let session, !alive else { return }
        _ = spawnTF(session: session)
    }

    func cancelTF(downloadId: String) {
        lock.lock()
        let session = tfSessions[downloadId]
        session?.cancelled = true
        session?.paused = false
        if let session { tfSessions.removeValue(forKey: downloadId) }
        let handle = engines[downloadId]
        if let handle { mdm_cancel(handle) }
        lock.unlock()
        if let session {
            mdm_discard_state(session.destination.path)
        }
    }

    func discardTFState(tempFileURL: URL) {
        mdm_discard_state(tempFileURL.path)
    }

    func isActive(downloadId: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return engines[downloadId] != nil
    }

    func start(downloadId: String,
               url: URL,
               destination: URL,
               connections: Int,
               onProgress: @escaping (Int64, Int64, Int) -> Void,
               onFinish: @escaping (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void) -> Bool {
        let box = Callback(id: downloadId, destination: destination, onProgress: onProgress, onFinish: onFinish)
        let ctx = Unmanaged.passRetained(box).toOpaque()
        DiagnosticsLog.log("mister start \(downloadId) host=\(url.host ?? "-") conns=\(connections)")

        let progress: mdm_progress_cb = { raw, downloaded, total, active in
            guard let raw else { return }
            let box = Unmanaged<Callback>.fromOpaque(raw).takeUnretainedValue()
            box.onProgress(Int64(downloaded), Int64(total), Int(active))
        }
        let done: mdm_done_cb = { raw, status, message in
            guard let raw else { return }
            let box = Unmanaged<Callback>.fromOpaque(raw).takeRetainedValue()
            let seconds = Date().timeIntervalSince(box.startedAt)
            DiagnosticsLog.log(String(format: "mister done %@ status=%d %.1fs", box.id, status, seconds))
            if status == 0 {
                let size = (try? FileManager.default.attributesOfItem(atPath: box.destination.path)[.size] as? NSNumber)?.int64Value ?? 0
                box.onFinish(.success((box.destination, size)))
            } else if status == 2 {
                box.onFinish(.failure(.networkError(NSError(
                    domain: "MisterDownloader", code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "已取消"]))))
            } else {
                let text = message.map { String(cString: $0) } ?? "下载失败"
                box.onFinish(.failure(.networkError(NSError(
                    domain: "MisterDownloader", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: text]))))
            }
            DispatchQueue.global(qos: .utility).async {
                MisterDownloader.shared.release(downloadId: box.id)
            }
        }

        let handle: UnsafeMutableRawPointer? = url.absoluteString.withCString { urlPtr in
            destination.path.withCString { destPtr in
                mdm_start(urlPtr, destPtr, UInt32(max(1, min(32, connections))), progress, done, ctx)
            }
        }
        guard let handle else {
            return false
        }
        lock.lock()
        engines[downloadId] = handle
        lock.unlock()
        return true
    }

    func cancel(downloadId: String) {
        lock.lock()
        let handle = engines[downloadId]
        lock.unlock()
        if let handle { mdm_cancel(handle) }
    }

    func discard(downloadId: String) {
        cancel(downloadId: downloadId)
        release(downloadId: downloadId)
    }

    private func release(downloadId: String) {
        lock.lock()
        let handle = engines.removeValue(forKey: downloadId)
        if let handle { mdm_free(handle) }
        lock.unlock()
    }
}
