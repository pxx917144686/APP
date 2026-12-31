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
        let generation: UUID
        let destination: URL
        let onProgress: (Int64, Int64, Int) -> Void
        let onFinish: (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void
        let startedAt = Date()

        init(id: String,
             generation: UUID,
             destination: URL,
             onProgress: @escaping (Int64, Int64, Int) -> Void,
             onFinish: @escaping (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void) {
            self.id = id
            self.generation = generation
            self.destination = destination
            self.onProgress = onProgress
            self.onFinish = onFinish
        }
    }

    private var engines: [String: UnsafeMutableRawPointer] = [:]
    private var tfSessions: [String: TFSession] = [:]
    private var generations: [String: UUID] = [:]
    private let lock = NSLock()

    private func isCurrent(downloadId: String, generation: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return engines[downloadId] != nil && generations[downloadId] == generation
    }

    private final class TFSession: @unchecked Sendable {
        let id: String
        let destination: URL
        let connections: Int
        var url: URL
        var onProgress: (Int64, Int64, Int) -> Void
        var onFinish: (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void
        // Written from pause/cancel under MisterDownloader.lock, read on engine
        // callback threads — needs its own synchronisation.
        private let flagLock = NSLock()
        private var _paused = false
        private var _cancelled = false
        var paused: Bool {
            get { flagLock.lock(); defer { flagLock.unlock() }; return _paused }
            set { flagLock.lock(); _paused = newValue; flagLock.unlock() }
        }
        var cancelled: Bool {
            get { flagLock.lock(); defer { flagLock.unlock() }; return _cancelled }
            set { flagLock.lock(); _cancelled = newValue; flagLock.unlock() }
        }

        init(id: String, destination: URL, connections: Int, url: URL,
             onProgress: @escaping (Int64, Int64, Int) -> Void,
             onFinish: @escaping (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void) {
            self.id = id
            self.destination = destination
            self.connections = connections
            self.url = url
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
                                url: url,
                                onProgress: onProgress, onFinish: onFinish)
            tfSessions[downloadId] = session
        }
        let alive = engines[downloadId] != nil
        lock.unlock()
        if alive { return true }
        return spawnTF(session: session)
    }

    private func spawnTF(session: TFSession) -> Bool {
        let generation = UUID()
        lock.lock()
        generations[session.id] = generation
        lock.unlock()
        let box = Callback(
            id: session.id,
            generation: generation,
            destination: session.destination,
            onProgress: { [session] bytes, total, connections in
                session.onProgress(bytes, total, connections)
            },
            onFinish: { [session] result in
                session.route(result)
            }
        )
        let ctx = Unmanaged.passRetained(box).toOpaque()
        DiagnosticsLog.log("mister start \(session.id) host=\(session.url.host ?? "-") conns=\(session.connections)")

        let progress: mdm_progress_cb = { raw, downloaded, total, active in
            guard let raw else { return }
            let box = Unmanaged<Callback>.fromOpaque(raw).takeUnretainedValue()
            box.onProgress(Int64(downloaded), Int64(total), Int(active))
        }
        let done: mdm_done_cb = { raw, status, message in
            guard let raw else { return }
            let box = Unmanaged<Callback>.fromOpaque(raw).takeRetainedValue()
            guard MisterDownloader.shared.isCurrent(downloadId: box.id, generation: box.generation) else {
                // pauseTF/cancelTF freed the engine, so the done fired by mdm_free has a
                // stale generation. Dropping it silently would leave a waiter on onFinish
                // hanging forever; route() swallows this error while paused.
                box.onFinish(.failure(.networkError(NSError(
                    domain: "MisterDownloader", code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "已取消"]))))
                return
            }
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
                MisterDownloader.shared.release(downloadId: box.id, generation: box.generation)
            }
        }

        let handle: UnsafeMutableRawPointer? = session.url.absoluteString.withCString { urlPtr in
            session.destination.path.withCString { destPtr in
                mdm_start_resumable(urlPtr, destPtr, UInt32(max(1, min(32, session.connections))), 0,
                                    0, progress, done, ctx)
            }
        }
        guard let handle else { return false }
        lock.lock()
        // pause/cancel may have removed the generation while the engine was starting;
        // registering anyway would orphan a running engine with no generation and
        // block every later respawn.
        let current = generations[session.id] == generation
        if current {
            engines[session.id] = handle
        }
        lock.unlock()
        if !current {
            mdm_free(handle)
            return false
        }
        return true
    }

    func pauseTF(downloadId: String) {
        lock.lock()
        let session = tfSessions[downloadId]
        session?.paused = true
        let handle = engines.removeValue(forKey: downloadId)
        generations.removeValue(forKey: downloadId)
        lock.unlock()
        if let handle { mdm_free(handle) }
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
        if session != nil { tfSessions.removeValue(forKey: downloadId) }
        let handle = engines.removeValue(forKey: downloadId)
        generations.removeValue(forKey: downloadId)
        lock.unlock()
        if let handle { mdm_free(handle) }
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
        let generation = UUID()
        lock.lock()
        generations[downloadId] = generation
        lock.unlock()
        let box = Callback(id: downloadId, generation: generation, destination: destination, onProgress: onProgress, onFinish: onFinish)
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
            guard MisterDownloader.shared.isCurrent(downloadId: box.id, generation: box.generation) else {
                // pauseTF/cancelTF freed the engine, so the done fired by mdm_free has a
                // stale generation. Dropping it silently would leave a waiter on onFinish
                // hanging forever; route() swallows this error while paused.
                box.onFinish(.failure(.networkError(NSError(
                    domain: "MisterDownloader", code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "已取消"]))))
                return
            }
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
                MisterDownloader.shared.release(downloadId: box.id, generation: box.generation)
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
        // Same spawn-window guard as startTF: a cancel/pause during start must not
        // leave a live engine registered.
        let current = generations[downloadId] == generation
        if current {
            engines[downloadId] = handle
        }
        lock.unlock()
        if !current {
            mdm_free(handle)
            return false
        }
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

    /// `generation` guards against a late done-callback freeing a *newer* engine that
    /// replaced this one; pass nil only for unconditional teardown (discard).
    private func release(downloadId: String, generation: UUID? = nil) {
        lock.lock()
        if let generation, generations[downloadId] != generation {
            lock.unlock()
            return
        }
        let handle = engines.removeValue(forKey: downloadId)
        generations.removeValue(forKey: downloadId)
        lock.unlock()
        if let handle { mdm_free(handle) }
    }
}
