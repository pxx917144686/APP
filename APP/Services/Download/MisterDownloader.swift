import Foundation

final class MisterDownloader {
    static let shared = MisterDownloader()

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
    private let lock = NSLock()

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
        lock.unlock()
        if let handle { mdm_free(handle) }
    }
}
