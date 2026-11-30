import Foundation

final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let targetURL: URL
    private let onProgress: @Sendable (Double) -> Void
    private let onFinish: @Sendable (Result<URL, Error>) -> Void

    init(
        targetURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void,
        onFinish: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.targetURL = targetURL
        self.onProgress = onProgress
        self.onFinish = onFinish
        super.init()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(0.999, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        onProgress(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            try? FileManager.default.removeItem(at: targetURL)
            try FileManager.default.moveItem(at: location, to: targetURL)
            onFinish(.success(targetURL))
        } catch {
            onFinish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        onFinish(.failure(error))
    }
}

private enum PatchFailure: LocalizedError {
    case blobCorrupt

    var errorDescription: String? {
        "增量数据校验失败"
    }
}

private final class UpdateProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var stored: URL?

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
        super.init()
    }

    var finishedFile: URL? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("update-blob-\(UUID().uuidString)")
        guard (try? FileManager.default.moveItem(at: location, to: target)) != nil else { return }
        lock.lock()
        stored = target
        lock.unlock()
    }
}

@MainActor
final class UpdateDownloader: ObservableObject {
    enum Phase: Equatable {
        case idle
        case preparing
        case downloading(Double)
        case finished(URL)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isIncremental = false
    @Published private(set) var totalBytes: Int64 = 0
    @Published private(set) var downloadedBytes: Int64 = 0

    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var delegate: UpdateDownloadDelegate?
    private var incrementalTask: Task<Void, Never>?
    private var progressThrottler: AsyncThrottler<Double>?

    var isDownloading: Bool {
        switch phase {
        case .preparing, .downloading: return true
        default: return false
        }
    }

    var progressFraction: Double {
        if case .downloading(let value) = phase { return value }
        return 0
    }

    func start(url: URL, version: String) {
        cancel()

        let directory = updatesDirectory()
        let target = directory.appendingPathComponent("APP_\(version).ipa")

        progressThrottler?.cancel()
        progressThrottler = AsyncThrottler<Double> { [weak self] fraction in
            guard let self, case .downloading = self.phase else { return }
            self.phase = .downloading(fraction)
        }
        let delegate = UpdateDownloadDelegate(
            targetURL: target,
            onProgress: { [weak self] fraction in
                Task { @MainActor in self?.progressThrottler?.send(fraction) }
            },
            onFinish: { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    switch result {
                    case .success(let fileURL):
                        self.pruneOldUpdates(keeping: fileURL)
                        self.phase = .finished(fileURL)
                    case .failure(let error):
                        self.phase = .failed(error.localizedDescription)
                    }
                    self.session?.finishTasksAndInvalidate()
                    self.session = nil
                    self.task = nil
                    self.delegate = nil
                }
            }
        )
        self.delegate = delegate

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 3600
        configuration.allowsCellularAccess = true

        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        self.session = session

        let task = session.downloadTask(with: url)
        self.task = task
        isIncremental = false
        totalBytes = 0
        downloadedBytes = 0
        phase = .downloading(0)
        task.resume()
    }

    func startIncremental(
        newURL: URL,
        newSize: Int64,
        version: String,
        baseURL: URL
    ) {
        cancel()

        let target = updatesDirectory().appendingPathComponent("APP_\(version).ipa")
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        configuration.allowsCellularAccess = true
        let session = URLSession(configuration: configuration)
        self.session = session

        isIncremental = true
        totalBytes = newSize
        downloadedBytes = 0
        phase = .preparing

        incrementalTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let plan = try await IncrementalIPAUpdater.makePlan(
                    baseURL: baseURL,
                    newURL: newURL,
                    newSize: newSize,
                    session: session
                )
                try Task.checkCancellation()
                await MainActor.run {
                    self.totalBytes = plan.downloadBytes
                    self.downloadedBytes = 0
                    self.phase = .downloading(0)
                }
                try await IncrementalIPAUpdater.apply(
                    plan: plan,
                    baseURL: baseURL,
                    newURL: newURL,
                    targetURL: target,
                    session: session
                ) { fraction in
                    Task { @MainActor in
                        guard self.isIncremental else { return }
                        guard case .downloading = self.phase else { return }
                        self.phase = .downloading(fraction)
                        self.downloadedBytes = Int64(Double(plan.downloadBytes) * fraction)
                    }
                }
                try Task.checkCancellation()
                await MainActor.run {
                    self.pruneOldUpdates(keeping: target)
                    self.phase = .finished(target)
                    self.incrementalTask = nil
                    self.session?.finishTasksAndInvalidate()
                    self.session = nil
                }
            } catch {
                if error is CancellationError || Task.isCancelled { return }
                await MainActor.run {
                    self.incrementalTask = nil
                    self.session?.invalidateAndCancel()
                    self.session = nil
                    self.isIncremental = false
                    self.totalBytes = 0
                    self.downloadedBytes = 0
                    self.start(url: newURL, version: version)
                }
            }
        }
    }

    func startPatch(
        baseURL: URL,
        manifestURL: URL,
        blobURL: URL,
        blobSize: Int64,
        newURL: URL,
        newSize: Int64,
        version: String
    ) {
        cancel()

        let target = updatesDirectory().appendingPathComponent("APP_\(version).ipa")
        let blobTarget = updatesDirectory().appendingPathComponent(".delta-\(version).bin")

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        configuration.allowsCellularAccess = true
        let session = URLSession(configuration: configuration)
        self.session = session

        isIncremental = true
        totalBytes = blobSize
        downloadedBytes = 0
        phase = .preparing

        incrementalTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                var manifestRequest = URLRequest(url: manifestURL)
                manifestRequest.timeoutInterval = 30
                manifestRequest.cachePolicy = .reloadIgnoringLocalCacheData
                let (manifestData, _) = try await session.data(for: manifestRequest)
                let manifest = try JSONDecoder().decode(PatchManifest.self, from: manifestData)
                try Task.checkCancellation()

                let delegate = UpdateProgressDelegate { fraction in
                    Task { @MainActor in
                        guard self.isIncremental else { return }
                        guard case .downloading = self.phase else { return }
                        self.phase = .downloading(fraction * 0.7)
                        self.downloadedBytes = Int64(Double(blobSize) * fraction)
                    }
                }
                var blobRequest = URLRequest(url: blobURL)
                blobRequest.timeoutInterval = 300
                blobRequest.cachePolicy = .reloadIgnoringLocalCacheData
                let (temporary, _) = try await session.download(for: blobRequest, delegate: delegate)
                let downloaded = delegate.finishedFile ?? temporary
                try? FileManager.default.removeItem(at: blobTarget)
                try FileManager.default.moveItem(at: downloaded, to: blobTarget)
                try Task.checkCancellation()

                let attributes = try FileManager.default.attributesOfItem(atPath: blobTarget.path)
                let received = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                guard received == manifest.blobSize,
                      try FileDelta.sha256(file: blobTarget) == manifest.blobSHA256 else {
                    throw PatchFailure.blobCorrupt
                }

                await MainActor.run {
                    self.phase = .downloading(0.7)
                    self.downloadedBytes = blobSize
                }

                let outcome = try PayloadPatcher.run(
                    baseIPA: baseURL,
                    manifest: manifest,
                    blob: blobTarget,
                    targetIPA: target
                ) { fraction in
                    Task { @MainActor in
                        guard self.isIncremental else { return }
                        guard case .downloading = self.phase else { return }
                        self.phase = .downloading(0.7 + fraction * 0.3)
                    }
                }
                try? FileManager.default.removeItem(at: blobTarget)
                try Task.checkCancellation()

                await MainActor.run {
                    self.pruneOldUpdates(keeping: outcome.ipaURL)
                    self.phase = .finished(outcome.ipaURL)
                    self.incrementalTask = nil
                    self.session?.finishTasksAndInvalidate()
                    self.session = nil
                }
            } catch {
                try? FileManager.default.removeItem(at: blobTarget)
                if error is CancellationError || Task.isCancelled { return }
                await MainActor.run {
                    self.session?.invalidateAndCancel()
                    self.session = nil
                    self.incrementalTask = nil
                    if FileManager.default.fileExists(atPath: baseURL.path) {
                        self.startIncremental(
                            newURL: newURL,
                            newSize: newSize,
                            version: version,
                            baseURL: baseURL
                        )
                    } else {
                        self.start(url: newURL, version: version)
                    }
                }
            }
        }
    }

    func fail(_ message: String) {
        cancel()
        phase = .failed(message)
    }

    func cancel() {
        progressThrottler?.cancel()
        progressThrottler = nil
        incrementalTask?.cancel()
        incrementalTask = nil
        task?.cancel()
        task = nil
        session?.invalidateAndCancel()
        session = nil
        delegate = nil
        isIncremental = false
        totalBytes = 0
        downloadedBytes = 0
        switch phase {
        case .preparing, .downloading:
            phase = .idle
        default:
            break
        }
    }

    private func pruneOldUpdates(keeping keep: URL) {
        let directory = updatesDirectory()
        let current = "APP_\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "").ipa"
        let preserved: Set<String> = [keep.lastPathComponent, current]
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }
        for url in items where isGeneratedUpdatePackage(url) && !preserved.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func isGeneratedUpdatePackage(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "ipa" else { return false }
        let name = url.deletingPathExtension().lastPathComponent
        guard name.hasPrefix("APP_") else { return false }
        let version = name.dropFirst(4)
        return !version.isEmpty && version.allSatisfy { $0.isNumber || $0 == "." }
    }

    private func updatesDirectory() -> URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Updates", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
