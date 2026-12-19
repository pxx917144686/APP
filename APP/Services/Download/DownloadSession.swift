import Foundation

final class DownloadSession {
    let downloadId: String

    var backgroundTask: URLSessionDownloadTask?
    var progressHandler: (@Sendable (DownloadProgress) -> Void)?
    var completionHandler: (@Sendable (Result<DownloadResult, DownloadError>) -> Void)?
    var startedAt: Date?
    var pipeline: DownloadProgressPipeline?
    var destination: URL?
    var storeItem: DownloadStoreItem?
    var resumeData: Data?
    var sessionType: String?

    var isStarting = false
    var isSegmented = false
    var isSuspended = false
    var isRetrying = false
    var isCompleted = false
    var autoRetried = false
    var authFallbackTried = false
    var maxConnections: Int = DownloadConnectionSettings.defaultValue

    var foreground: ForegroundTransfer?
    var resources = CompositeDisposable()

    init(downloadId: String) {
        self.downloadId = downloadId
    }

    func dispose() {
        resources.dispose()
        foreground?.dispose()
        backgroundTask?.cancel()
        pipeline?.finish()
    }
}
