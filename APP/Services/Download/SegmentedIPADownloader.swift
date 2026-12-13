import Foundation

enum DownloadConnectionSettings {
    static let key = "download_max_connections"
    private static let migrationKey = "download_max_connections_migrated_v2"
    static let minimum = 8
    static let maximum = 32
    static let fallback = 24
    static let presets = [8, 16, 24, 32]
    static let minSegmentSize: Int64 = 2 * 1024 * 1024
    static let dynamicSplitMinimum: Int64 = 2 * 1024 * 1024

    static var defaultValue: Int {
        let stored = UserDefaults.standard.integer(forKey: key)
        guard stored != 0 else { return fallback }
        return migrated(stored)
    }

    private static func migrated(_ stored: Int) -> Int {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: migrationKey) == false else { return clamp(stored) }
        defaults.set(true, forKey: migrationKey)
        let raised = clamp(max(stored, fallback))
        defaults.set(raised, forKey: key)
        return raised
    }

    static func clamp(_ value: Int) -> Int {
        min(maximum, max(minimum, value))
    }

    static func effectiveLimit(_ limit: Int, totalBytes: Int64) -> Int {
        let capped = clamp(limit)
        guard totalBytes > 0 else { return capped }
        let possible = Int((totalBytes + minSegmentSize - 1) / minSegmentSize)
        return max(1, min(capped, max(1, possible)))
    }
}

final class SegmentedIPADownloader: NSObject, @unchecked Sendable {
    static let shared = SegmentedIPADownloader()

    static let minSegmentSize: Int64 = DownloadConnectionSettings.minSegmentSize
    static let maxSegmentRetries = 2
    static var stallTimeout: TimeInterval = 45
    private static let stallCheckInterval: TimeInterval = 5
    private static let alignment: Int64 = 4 * 1024
    private static let resumeWriteInterval: TimeInterval = 0.5
    private static let resumeWriteBytes: Int64 = 1 * 1024 * 1024

    typealias ProgressHandler = @Sendable (Int64, Int64, Int) -> Void
    typealias FinishHandler = @Sendable (Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) -> Void

    enum Outcome {
        case success(tempFileURL: URL, totalBytes: Int64)
        case failure(DownloadError)
    }

    private enum FinishCleanup {
        case keepAll
        case deleteResumeOnly
    }

    private final class FetchingPart {
        let offset: Int64
        let expectedLength: Int64
        let startedAt: Double
        var buffer: Data
        var task: URLSessionDataTask?

        init(offset: Int64, expectedLength: Int64) {
            self.offset = offset
            self.expectedLength = expectedLength
            self.startedAt = CFAbsoluteTimeGetCurrent()
            self.buffer = Data()
            if expectedLength > 0 && expectedLength <= 16 * 1024 * 1024 {
                self.buffer.reserveCapacity(Int(expectedLength))
            }
        }

        var range: Range<Int64> {
            offset ..< offset + expectedLength
        }

        var received: Int64 {
            Int64(buffer.count)
        }
    }

    private struct ResumeStateV2: Codable {
        var version: Int
        var url: String
        var totalSize: Int64
        var ranges: [[Int64]]
    }

    private struct ResumeSegmentV1: Codable {
        var start: Int64
        var end: Int64
        var received: Int64
    }

    private struct ResumeStateV1: Codable {
        var version: Int
        var url: String
        var totalSize: Int64
        var segments: [ResumeSegmentV1]
    }

    private struct State {
        var url: URL
        var tempFileURL: URL
        var totalSize: Int64
        var rangeSupported: Bool
        var allowFullResponse: Bool
        var maxConnections: Int
        var partSize: Int64
        var session: URLSession?
        var file: ManagedFile?
        var filled: RangeSet<Int64>
        var fetching: [Int64: FetchingPart]
        var retries: [Int64: Int]
        var completeReported: Bool
        var streamEnded: Bool
        let handler: DownloadHandler
        var userCancelled: Bool
        var paused: Bool
        var finished: Bool
        var lastDataAt: Date
        var lastResumeWriteAt: Date
        var lastResumeWriteBytes: Int64
        var stallTimer: DispatchSourceTimer?
        var meter: DownloadThroughputMeter
        var onProgress: ProgressHandler
        var onFinish: FinishHandler
    }

    private let lock = NSLock()
    private var states: [String: State] = [:]
    private var foregroundObserver: NSObjectProtocol?
    private let foregroundQueue = OperationQueue()

    override init() {
        super.init()
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("UIApplicationWillEnterForegroundNotification"),
            object: nil,
            queue: foregroundQueue
        ) { [weak self] _ in
            self?.resetStallBaseline()
        }
    }

    deinit {
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
    }

    private func resetStallBaseline() {
        locked {
            for key in Array(states.keys) {
                states[key]?.lastDataAt = Date()
            }
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func start(
        downloadId: String,
        url: URL,
        tempFileURL: URL,
        maxConnections: Int = DownloadConnectionSettings.defaultValue,
        allowsSystemProxy: Bool = false,
        onProgress: @escaping ProgressHandler,
        onFinish: @escaping FinishHandler
    ) async {
        if locked({
            if let existing = states[downloadId], !existing.finished {
                states[downloadId]?.onProgress = onProgress
                states[downloadId]?.onFinish = onFinish
                return true
            }
            return false
        }) {
            return
        }

        let connectionLimit = DownloadConnectionSettings.clamp(maxConnections)
        let handler = DownloadHandler(downloadId: downloadId, owner: self)
        let placeholder = State(
            url: url,
            tempFileURL: tempFileURL,
            totalSize: 0,
            rangeSupported: false,
            allowFullResponse: true,
            maxConnections: connectionLimit,
            partSize: 0,
            session: nil,
            file: nil,
            filled: RangeSet<Int64>(),
            fetching: [:],
            retries: [:],
            completeReported: false,
            streamEnded: false,
            handler: handler,
            userCancelled: false,
            paused: false,
            finished: false,
            lastDataAt: Date(),
            lastResumeWriteAt: Date.distantPast,
            lastResumeWriteBytes: 0,
            stallTimer: nil,
            meter: DownloadThroughputMeter(),
            onProgress: onProgress,
            onFinish: onFinish
        )
        locked { states[downloadId] = placeholder }

        let probeResponse = await HeaderProbe().probe(
            url: url,
            headers: [
                "Accept-Encoding": "identity",
                "Accept": "*/*",
                "Range": "bytes=0-0"
            ],
            allowsSystemProxy: allowsSystemProxy
        )

        var totalSize: Int64 = 0
        var rangeSupported = false
        if let http = probeResponse {
            if http.statusCode == 206, let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
               let parsed = Self.parseTotalSize(from: contentRange), parsed > 0 {
                rangeSupported = true
                totalSize = parsed
            } else if http.statusCode == 200, http.expectedContentLength > 0 {
                rangeSupported = false
                totalSize = Int64(http.expectedContentLength)
            }
        }

        var resumeFilled = RangeSet<Int64>()
        if rangeSupported, totalSize > 0 {
            if let saved = Self.loadResumeState(tempFileURL: tempFileURL, url: url, totalSize: totalSize) {
                resumeFilled = saved
            }
        }

        var cancelledDuringProbe = false
        var setupFailed = false

        locked {
            guard var state = states[downloadId], !state.finished else {
                cancelledDuringProbe = true
                return
            }
            if state.userCancelled {
                cancelledDuringProbe = true
                state.finished = true
                states.removeValue(forKey: downloadId)
                return
            }

            let isResume = rangeSupported && totalSize > 0 && !resumeFilled.isEmpty
            if !isResume {
                try? FileManager.default.removeItem(at: tempFileURL)
                try? FileManager.default.removeItem(at: Self.resumeFilePath(for: tempFileURL))
                resumeFilled = RangeSet<Int64>()
            }

            guard let file = ManagedFile(path: tempFileURL.path, create: true) else {
                setupFailed = true
                state.finished = true
                states.removeValue(forKey: downloadId)
                return
            }
            if totalSize > 0 {
                _ = file.truncate(totalSize)
            }

            let limit = DownloadConnectionSettings.effectiveLimit(connectionLimit, totalBytes: totalSize)
            let partSize = Self.makePartSize(totalSize: totalSize, rangeSupported: rangeSupported, parallelParts: limit)
            let session = URLSession(
                configuration: Self.makeSessionConfiguration(maxConnections: limit, allowsSystemProxy: allowsSystemProxy),
                delegate: handler,
                delegateQueue: nil
            )

            state.fetching.removeAll()
            state.session = session
            state.file = file
            state.totalSize = totalSize
            state.rangeSupported = rangeSupported
            state.allowFullResponse = !rangeSupported
            state.maxConnections = limit
            state.partSize = partSize
            state.filled = resumeFilled
            state.lastResumeWriteBytes = resumeFilled.totalLength
            states[downloadId] = state
        }

        if cancelledDuringProbe {
            onFinish(.failure(.unknownError("download_cancelled".localized)))
            return
        }
        if setupFailed {
            onFinish(.failure(.fileSystemError("dl_err_file_system".localized)))
            return
        }

        if rangeSupported, totalSize > 0, resumeFilled.totalLength >= totalSize {
            NSLog("[SegmentedDownloader] \(downloadId) resume: all ranges complete, finalize directly")
            emitFinish(
                downloadId: downloadId,
                outcome: Self.finalOutcome(tempFileURL: tempFileURL, totalSize: totalSize, received: totalSize),
                cleanup: .deleteResumeOnly
            )
            return
        }

        let deferredByPause: Bool = locked {
            guard let state = states[downloadId], !state.finished, !state.userCancelled else { return false }
            return state.paused
        }
        if deferredByPause {
            NSLog("[SegmentedDownloader] \(downloadId) paused during probe, defer launch")
            return
        }

        checkState(downloadId: downloadId)
        startStallWatchdog(downloadId: downloadId)

        NSLog("[SegmentedDownloader] \(downloadId) start, size=\(totalSize), range=\(rangeSupported), parts=\(Self.makePartSize(totalSize: totalSize, rangeSupported: rangeSupported, parallelParts: connectionLimit)), connections=\(connectionLimit), resumed=\(resumeFilled.totalLength)")
    }

    func discard(downloadId: String) {
        let tasks: [URLSessionTask] = locked {
            guard var state = states[downloadId] else { return [] }
            state.userCancelled = true
            state.finished = true
            state.stallTimer?.cancel()
            state.stallTimer = nil
            for (offset, part) in state.fetching {
                if !part.buffer.isEmpty, let file = state.file, file.write(part.buffer, at: offset) {
                    state.filled.insert(contentsOf: offset ..< offset + Int64(part.buffer.count))
                }
            }
            let tasks = state.fetching.values.compactMap { $0.task }
            state.fetching.removeAll()
            state.session?.invalidateAndCancel()
            state.session = nil
            state.file?.closeFile()
            state.file = nil
            states.removeValue(forKey: downloadId)
            return tasks
        }
        tasks.forEach { $0.cancel() }
    }

    func pause(downloadId: String) {
        let tasks: [URLSessionTask] = locked {
            guard var state = states[downloadId], !state.finished, !state.paused else { return [] }
            state.paused = true
            state.stallTimer?.cancel()
            state.stallTimer = nil

            var tasks: [URLSessionTask] = []
            for (offset, part) in state.fetching {
                if !part.buffer.isEmpty, let file = state.file, file.write(part.buffer, at: offset) {
                    state.filled.insert(contentsOf: offset ..< offset + Int64(part.buffer.count))
                }
                if let task = part.task {
                    tasks.append(task)
                }
                state.retries.removeValue(forKey: offset)
            }
            state.fetching.removeAll()
            if !state.rangeSupported {
                state.filled = RangeSet<Int64>()
            }
            states[downloadId] = state
            return tasks
        }
        tasks.forEach { $0.cancel() }
        persistResumeState(downloadId: downloadId, force: true)
    }

    func isPaused(downloadId: String) -> Bool {
        locked { states[downloadId]?.paused == true }
    }

    @discardableResult
    func resume(downloadId: String) -> Bool {
        let accepted: Bool = locked {
            guard var state = states[downloadId], !state.finished, state.paused else { return false }
            state.paused = false
            state.lastDataAt = Date()
            states[downloadId] = state
            return true
        }
        guard accepted else { return false }
        checkState(downloadId: downloadId)
        startStallWatchdog(downloadId: downloadId)
        return true
    }

    func cancel(downloadId: String) {
        var cancelled = false
        let tasks: [URLSessionTask] = locked {
            guard var state = states[downloadId], !state.finished else { return [] }
            state.userCancelled = true
            state.finished = true
            state.stallTimer?.cancel()
            state.stallTimer = nil
            for (offset, part) in state.fetching {
                if !part.buffer.isEmpty, let file = state.file, file.write(part.buffer, at: offset) {
                    state.filled.insert(contentsOf: offset ..< offset + Int64(part.buffer.count))
                }
            }
            let tasks = state.fetching.values.compactMap { $0.task }
            state.fetching.removeAll()
            state.session?.invalidateAndCancel()
            state.session = nil
            state.file?.closeFile()
            state.file = nil
            states[downloadId] = state
            cancelled = true
            return tasks
        }
        tasks.forEach { $0.cancel() }
        if cancelled {
            persistResumeState(downloadId: downloadId, force: true)
            emitFinish(
                downloadId: downloadId,
                outcome: .failure(.unknownError("download_cancelled".localized)),
                cleanup: .keepAll
            )
        }
    }

    private func checkState(downloadId: String) {
        var launches: [(offset: Int64, length: Int64)] = []
        var shouldFinish = false
        var shouldReport = false
        var reportBytes: Int64 = 0
        var reportTotal: Int64 = 0
        var reportConnections = 0
        var onProgress: ProgressHandler?
        var file: ManagedFile?

        locked {
            guard var state = states[downloadId], !state.finished, !state.paused, !state.userCancelled else { return }

            if !state.rangeSupported {
                if state.fetching.isEmpty, !state.streamEnded {
                    if !state.filled.isEmpty {
                        state.filled = RangeSet<Int64>()
                        _ = state.file?.truncate(0)
                    }
                    launches.append((0, Int64.max))
                    state.fetching[0] = FetchingPart(offset: 0, expectedLength: Int64.max)
                    reportBytes = 0
                    reportTotal = 0
                    reportConnections = 1
                    onProgress = state.onProgress
                    shouldReport = true
                } else if state.fetching.isEmpty, state.streamEnded, !state.completeReported {
                    state.completeReported = true
                    shouldFinish = true
                }
                file = state.file
                states[downloadId] = state
                return
            }

            var missing = RangeSet<Int64>()
            if state.rangeSupported, state.totalSize > 0 {
                missing.insert(contentsOf: 0 ..< state.totalSize)
            } else {
                missing.insert(contentsOf: 0 ..< Int64.max)
            }
            missing.subtract(state.filled)

            var inflight = RangeSet<Int64>()
            for part in state.fetching.values {
                inflight.insert(contentsOf: part.range)
            }
            missing.subtract(inflight)

            if state.totalSize > 0 {
                missing.remove(contentsOf: state.totalSize ..< Int64.max)
            }

            let drained = missing.isEmpty && state.fetching.isEmpty
            if drained, !state.completeReported {
                if state.rangeSupported, state.totalSize > 0 {
                    state.completeReported = true
                    shouldFinish = true
                } else if !state.rangeSupported, state.streamEnded {
                    state.completeReported = true
                    shouldFinish = true
                }
            }

            if !shouldFinish {
                while state.fetching.count < state.maxConnections, !missing.isEmpty {
                    guard let range = Self.takeRange(&missing, partSize: state.partSize, totalSize: state.totalSize) else {
                        break
                    }
                    let length = range.upperBound - range.lowerBound
                    guard length > 0 else { break }
                    launches.append((range.lowerBound, length))
                    state.fetching[range.lowerBound] = FetchingPart(offset: range.lowerBound, expectedLength: length)
                }

                if !launches.isEmpty {
                    reportBytes = state.filled.totalLength + state.fetching.values.reduce(Int64(0)) { $0 + $1.received }
                    reportTotal = state.totalSize
                    reportConnections = state.fetching.count
                    onProgress = state.onProgress
                    shouldReport = true
                }
            }

            file = state.file
            states[downloadId] = state
        }

        if shouldFinish {
            let final: (tempFileURL: URL, totalSize: Int64)? = locked {
                guard let state = states[downloadId] else { return nil }
                return (state.tempFileURL, state.totalSize)
            }
            if let final {
                let received: Int64 = locked { states[downloadId]?.filled.totalLength ?? 0 }
                emitFinish(
                    downloadId: downloadId,
                    outcome: Self.finalOutcome(tempFileURL: final.tempFileURL, totalSize: final.totalSize, received: received),
                    cleanup: .deleteResumeOnly
                )
            }
            return
        }

        guard !launches.isEmpty, let session = locked({ states[downloadId]?.session }), let file else { return }

        for launch in launches {
            let request = Self.makeRequest(
                url: locked { states[downloadId]?.url } ?? URL(fileURLWithPath: "/"),
                offset: launch.offset,
                length: launch.length,
                rangeSupported: locked { states[downloadId]?.rangeSupported ?? false }
            )
            let task = session.dataTask(with: request)
            task.taskDescription = "\(downloadId)#\(launch.offset)"

            var accepted = false
            locked {
                if let state = states[downloadId], !state.finished, !state.paused, !state.userCancelled,
                   let part = state.fetching[launch.offset] {
                    part.task = task
                    states[downloadId] = state
                    accepted = true
                }
            }
            if accepted {
                task.resume()
            } else {
                task.cancel()
            }
        }

        if shouldReport, let onProgress {
            onProgress(reportBytes, reportTotal, reportConnections)
        }
        _ = file
    }

    private static func takeRange(_ missing: inout RangeSet<Int64>, partSize: Int64, totalSize: Int64) -> Range<Int64>? {
        guard let first = missing.ranges.first else { return nil }
        var lower = first.lowerBound
        if lower % alignment != 0, lower < Int64.max - alignment {
            let aligned = ((lower + alignment - 1) / alignment) * alignment
            if aligned < first.upperBound {
                lower = aligned
            }
        }
        var upper: Int64
        if partSize >= Int64.max / 2 {
            upper = first.upperBound
        } else {
            upper = min(lower + partSize, first.upperBound)
        }
        if totalSize > 0 {
            upper = min(upper, totalSize)
        }
        guard upper > lower else { return nil }
        missing.remove(contentsOf: lower ..< upper)
        return lower ..< upper
    }

    fileprivate func handleResponse(
        downloadId: String,
        offset: Int64,
        response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            return
        }

        var disposition: URLSession.ResponseDisposition = .cancel
        var failure: Error?
        var fatal = false

        locked {
            guard let state = states[downloadId], !state.finished, let part = state.fetching[offset] else { return }
            let okStatus = (200 ... 299).contains(http.statusCode)
            let acceptable = okStatus && (state.allowFullResponse || http.statusCode == 206)

            if acceptable {
                if !state.allowFullResponse,
                   let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                   let start = Self.parseRangeStart(from: contentRange), start != part.offset {
                    failure = NSError(
                        domain: "DownloadManager",
                        code: -6,
                        userInfo: [NSLocalizedDescriptionKey: "dl_err_failed_retry".localized + " (Content-Range \(start) != \(part.offset))"]
                    )
                } else {
                    disposition = .allow
                }
            } else {
                failure = NSError(
                    domain: "DownloadManager",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "dl_err_failed_retry".localized + " (HTTP \(http.statusCode))"]
                )
                fatal = Self.isFatalStatusCode(http.statusCode)
            }
        }

        completionHandler(disposition)
        if let failure {
            handleFailure(downloadId: downloadId, offset: offset, error: failure, fatal: fatal)
        }
    }

    fileprivate func handleData(downloadId: String, offset: Int64, data: Data) {
        var shouldPersist = false
        var bytes: Int64 = 0
        var total: Int64 = 0
        var connections = 0
        var onProgress: ProgressHandler?

        var ioFailure = false
        locked {
            guard var state = states[downloadId], !state.finished, !state.paused else { return }

            if !state.rangeSupported {
                let writeOffset = state.filled.totalLength
                if let file = state.file, file.write(data, at: writeOffset) {
                    state.filled.insert(contentsOf: writeOffset ..< writeOffset + Int64(data.count))
                } else {
                    ioFailure = true
                }
                state.lastDataAt = Date()
                bytes = state.filled.totalLength
                total = 0
                connections = 1
                onProgress = state.onProgress
                states[downloadId] = state
                return
            }

            guard let part = state.fetching[offset] else { return }
            let remaining = max(0, part.expectedLength - part.received)
            if remaining > 0 {
                part.buffer.append(data.prefix(Int(min(Int64(data.count), remaining))))
            }
            state.lastDataAt = Date()

            bytes = state.filled.totalLength + state.fetching.values.reduce(Int64(0)) { $0 + $1.received }
            total = state.totalSize
            connections = state.fetching.count
            onProgress = state.onProgress

            let now = Date()
            let delta = state.filled.totalLength - state.lastResumeWriteBytes
            let dueByTime = state.rangeSupported && !state.filled.isEmpty
                && now.timeIntervalSince(state.lastResumeWriteAt) >= Self.resumeWriteInterval
            if dueByTime || delta >= Self.resumeWriteBytes {
                state.lastResumeWriteAt = now
                state.lastResumeWriteBytes = state.filled.totalLength
                shouldPersist = true
            }
            states[downloadId] = state
        }

        if ioFailure {
            emitFinish(downloadId: downloadId, outcome: .failure(.fileSystemError("dl_err_file_system".localized)), cleanup: .keepAll)
            return
        }
        if let onProgress {
            onProgress(bytes, total, connections)
        }
        if shouldPersist {
            persistResumeState(downloadId: downloadId, force: false)
        }
    }

    fileprivate func handleCompletion(downloadId: String, offset: Int64, error: Error?) {
        if let error {
            let nsError = error as NSError
            let isPauseCancel: Bool = locked {
                guard let state = states[downloadId] else { return false }
                return state.paused || state.userCancelled || state.finished
            }
            if isPauseCancel, nsError.code == NSURLErrorCancelled || nsError.domain == NSURLErrorDomain {
                locked {
                    if var state = states[downloadId] {
                        state.fetching.removeValue(forKey: offset)
                        states[downloadId] = state
                    }
                }
                return
            }
            handleFailure(downloadId: downloadId, offset: offset, error: error, fatal: Self.isFatal(error))
            return
        }

        var shouldCheck = false
        var fatalError: DownloadError?

        locked {
            guard var state = states[downloadId], !state.finished else { return }
            guard let part = state.fetching.removeValue(forKey: offset) else { return }

            let elapsed = CFAbsoluteTimeGetCurrent() - part.startedAt
            state.meter.add(bytes: part.received, start: part.startedAt, end: part.startedAt + max(elapsed, 0.001))

            if state.userCancelled {
                states[downloadId] = state
                return
            }

            if state.rangeSupported, part.received != part.expectedLength {
                let retries = state.retries[offset, default: 0] + 1
                state.retries[offset] = retries
                if retries > Self.maxSegmentRetries {
                    fatalError = .networkError(NSError(
                        domain: "DownloadManager",
                        code: -5,
                        userInfo: [NSLocalizedDescriptionKey: "dl_err_failed_retry".localized + " (short read \(part.received)/\(part.expectedLength))"]
                    ))
                }
                states[downloadId] = state
                shouldCheck = true
                return
            }

            if !state.rangeSupported {
                state.streamEnded = true
            }

            var wrote = true
            if !part.buffer.isEmpty {
                if let file = state.file, file.write(part.buffer, at: part.offset) {
                    state.filled.insert(contentsOf: part.offset ..< part.offset + Int64(part.buffer.count))
                } else {
                    wrote = false
                    if state.rangeSupported {
                        let retries = state.retries[offset, default: 0] + 1
                        state.retries[offset] = retries
                        if retries > Self.maxSegmentRetries {
                            fatalError = .fileSystemError("dl_err_file_system".localized)
                        }
                        shouldCheck = true
                    } else {
                        fatalError = .fileSystemError("dl_err_file_system".localized)
                    }
                }
            }
            if state.rangeSupported, fatalError == nil, wrote {
                state.retries.removeValue(forKey: offset)
            }
            states[downloadId] = state
            shouldCheck = true
        }

        if let fatalError {
            emitFinish(downloadId: downloadId, outcome: .failure(fatalError), cleanup: .keepAll)
            return
        }
        if shouldCheck {
            let attempt: Int = locked { states[downloadId]?.retries[offset] ?? 0 }
            if attempt > 0 {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + min(Double(attempt) * 0.4, 2.0)) { [weak self] in
                    self?.checkState(downloadId: downloadId)
                }
            } else {
                checkState(downloadId: downloadId)
            }
        }
    }

    private func handleFailure(downloadId: String, offset: Int64, error: Error, fatal: Bool) {
        var outcome: Outcome?

        locked {
            guard var state = states[downloadId], !state.finished else { return }
            state.fetching.removeValue(forKey: offset)

            if state.paused || state.userCancelled {
                states[downloadId] = state
                return
            }

            let retries = state.retries[offset, default: 0] + 1
            state.retries[offset] = retries
            NSLog("[SegmentedDownloader] \(downloadId) part \(offset) failed (\(error.localizedDescription)), attempt \(retries)/\(Self.maxSegmentRetries + 1)")

            if fatal || retries > Self.maxSegmentRetries {
                outcome = .failure(Self.mapNetworkError(error))
            }
            states[downloadId] = state
        }

        if let outcome {
            emitFinish(downloadId: downloadId, outcome: outcome, cleanup: .keepAll)
        } else {
            let attempt: Int = locked { states[downloadId]?.retries[offset] ?? 1 }
            let delay = min(Double(attempt) * 0.4, 2.0)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.checkState(downloadId: downloadId)
            }
        }
    }

    private func persistResumeState(downloadId: String, force: Bool) {
        let payload: (URL, URL, Int64, [Range<Int64>])? = locked {
            guard let state = states[downloadId], state.rangeSupported, state.totalSize > 0,
                  (!state.userCancelled || force), (!state.finished || force) else { return nil }
            return (state.tempFileURL, state.url, state.totalSize, state.filled.ranges)
        }
        guard let payload else { return }
        Self.writeResumeState(tempFileURL: payload.0, url: payload.1, totalSize: payload.2, ranges: payload.3)
    }

    private func startStallWatchdog(downloadId: String) {
        locked {
            guard var state = states[downloadId], !state.finished, !state.paused else { return }
            state.lastDataAt = Date()
            if state.stallTimer != nil {
                states[downloadId] = state
                return
            }
            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            timer.schedule(deadline: .now() + Self.stallCheckInterval, repeating: Self.stallCheckInterval)
            timer.setEventHandler { [weak self] in
                self?.checkStall(downloadId: downloadId)
            }
            state.stallTimer = timer
            states[downloadId] = state
            timer.resume()
        }
    }

    private func checkStall(downloadId: String) {
        var outcome: Outcome?
        locked {
            guard let state = states[downloadId], !state.finished, !state.userCancelled, !state.paused else { return }
            guard Date().timeIntervalSince(state.lastDataAt) > Self.stallTimeout else { return }
            NSLog("[SegmentedDownloader] \(downloadId) stall detected (> \(Self.stallTimeout)s without data)")
            outcome = .failure(Self.mapNetworkError(NSError(
                domain: NSURLErrorDomain,
                code: NSURLErrorTimedOut,
                userInfo: [NSLocalizedDescriptionKey: "dl_err_timeout".localized]
            )))
            states[downloadId] = state
        }
        if let outcome {
            emitFinish(downloadId: downloadId, outcome: outcome, cleanup: .keepAll)
        }
    }

    private func emitFinish(downloadId: String, outcome: Outcome, cleanup: FinishCleanup) {
        let captured: (onProgress: ProgressHandler, onFinish: FinishHandler, received: Int64, total: Int64, tempFileURL: URL, session: URLSession?, file: ManagedFile?)? = locked {
            guard var state = states[downloadId] else { return nil }
            state.stallTimer?.cancel()
            state.stallTimer = nil
            states.removeValue(forKey: downloadId)
            return (state.onProgress, state.onFinish, state.filled.totalLength, state.totalSize, state.tempFileURL, state.session, state.file)
        }
        guard let captured else { return }

        captured.session?.invalidateAndCancel()
        captured.file?.sync()
        captured.file?.closeFile()

        if case .deleteResumeOnly = cleanup {
            try? FileManager.default.removeItem(at: Self.resumeFilePath(for: captured.tempFileURL))
        }

        let result: Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>
        switch outcome {
        case .success(let tempFileURL, let totalBytes):
            result = .success((tempFileURL, totalBytes))
        case .failure(let error):
            result = .failure(error)
        }

        let progress = captured.onProgress
        let finish = captured.onFinish
        DispatchQueue.global(qos: .userInitiated).async {
            progress(captured.received, captured.total, 0)
            finish(result)
        }
    }

    private static func makePartSize(totalSize: Int64, rangeSupported: Bool, parallelParts: Int) -> Int64 {
        guard rangeSupported else { return Int64.max }
        if totalSize > 0 && totalSize <= 512 * 1024 {
            return 16 * 1024
        }
        if totalSize > 0 && totalSize <= 8 * 1024 * 1024 {
            return 128 * 1024
        }
        return 512 * 1024
    }

    private static func makeSessionConfiguration(maxConnections: Int, allowsSystemProxy: Bool) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        if !allowsSystemProxy {
            config.connectionProxyDictionary = [
                "HTTPEnable": 0,
                "HTTPSEnable": 0,
                "SOCKSEnable": 0,
                "HTTPProxy": "",
                "HTTPSProxy": "",
                "SOCKSProxy": ""
            ]
        }
        config.httpMaximumConnectionsPerHost = max(1, maxConnections)
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 7200
        config.allowsCellularAccess = true
        
        
        config.waitsForConnectivity = false
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.tlsMaximumSupportedProtocolVersion = .TLSv13
        config.networkServiceType = .default
        config.httpCookieStorage = HTTPCookieStorage.shared
        return config
    }

    private static func makeRequest(url: URL, offset: Int64, length: Int64, rangeSupported: Bool) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        if rangeSupported {
            let end = offset + length - 1
            request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
        }
        return request
    }

    private static func finalOutcome(tempFileURL: URL, totalSize: Int64, received: Int64) -> Outcome {
        if totalSize > 0 {
            let attributes = try? FileManager.default.attributesOfItem(atPath: tempFileURL.path)
            let actual = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            if actual != totalSize {
                return .failure(.networkError(NSError(
                    domain: "DownloadManager",
                    code: -3,
                    userInfo: [NSLocalizedDescriptionKey: "dl_err_size_mismatch".localized(actual, totalSize)]
                )))
            }
            return .success(tempFileURL: tempFileURL, totalBytes: totalSize)
        }
        guard received > 0 else {
            return .failure(.fileSystemError("dl_err_empty_data".localized))
        }
        return .success(tempFileURL: tempFileURL, totalBytes: received)
    }

    private static func resumeFilePath(for tempFileURL: URL) -> URL {
        URL(fileURLWithPath: tempFileURL.path + ".segresume")
    }

    private static func loadResumeState(tempFileURL: URL, url: URL, totalSize: Int64) -> RangeSet<Int64>? {
        guard totalSize > 0 else { return nil }
        guard let data = try? Data(contentsOf: resumeFilePath(for: tempFileURL)) else { return nil }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: tempFileURL.path),
              (attributes[.size] as? NSNumber)?.int64Value == totalSize else {
            return nil
        }

        if let state = try? JSONDecoder().decode(ResumeStateV2.self, from: data), state.version == 2 {
            guard let savedURL = URL(string: state.url), savedURL.host == url.host, savedURL.path == url.path,
                  state.totalSize == totalSize, !state.ranges.isEmpty else { return nil }
            var set = RangeSet<Int64>()
            for pair in state.ranges where pair.count == 2 {
                let start = pair[0]
                let end = pair[1]
                guard start >= 0, end > start, end <= totalSize else { return nil }
                set.insert(contentsOf: start ..< end)
            }
            return set.isEmpty ? nil : set
        }

        if let state = try? JSONDecoder().decode(ResumeStateV1.self, from: data), state.version == 1 {
            guard let savedURL = URL(string: state.url), savedURL.host == url.host, savedURL.path == url.path,
                  state.totalSize == totalSize, !state.segments.isEmpty else { return nil }
            var set = RangeSet<Int64>()
            for segment in state.segments {
                guard segment.start >= 0, segment.end >= segment.start, segment.end <= totalSize,
                      segment.received >= 0 else { return nil }
                let length = segment.end - segment.start + 1
                guard segment.received <= length else { return nil }
                if segment.received > 0 {
                    set.insert(contentsOf: segment.start ..< segment.start + segment.received)
                }
            }
            return set.isEmpty ? nil : set
        }

        return nil
    }

    private static func writeResumeState(tempFileURL: URL, url: URL, totalSize: Int64, ranges: [Range<Int64>]) {
        guard totalSize > 0 else { return }
        let state = ResumeStateV2(
            version: 2,
            url: url.absoluteString,
            totalSize: totalSize,
            ranges: ranges.map { [$0.lowerBound, $0.upperBound] }
        )
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: resumeFilePath(for: tempFileURL), options: .atomic)
    }

    private static func isFatal(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == "DownloadManager" {
            return isFatalStatusCode(nsError.code)
        }
        guard nsError.domain == NSURLErrorDomain else { return false }
        switch nsError.code {
        case NSURLErrorBadURL, NSURLErrorUnsupportedURL, NSURLErrorUserAuthenticationRequired,
             NSURLErrorNoPermissionsToReadFile, NSURLErrorDataLengthExceedsMaximum:
            return true
        default:
            return false
        }
    }

    private static func isFatalStatusCode(_ code: Int) -> Bool {
        code == 401 || code == 403 || code == 404 || code == 410
    }

    private static func mapNetworkError(_ error: Error) -> DownloadError {
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else {
            return .networkError(error)
        }
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet:
            return .networkError(NSError(domain: "DownloadManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "dl_err_offline".localized]))
        case NSURLErrorTimedOut:
            return .networkError(NSError(domain: "DownloadManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "dl_err_timeout".localized]))
        case NSURLErrorCancelled:
            return .unknownError("download_cancelled".localized)
        default:
            return .networkError(NSError(domain: "DownloadManager", code: nsError.code, userInfo: [NSLocalizedDescriptionKey: "dl_err_failed_retry".localized + " (NSURLError \(nsError.code))"]))
        }
    }

    private static func parseTotalSize(from contentRange: String) -> Int64? {
        guard let slashIndex = contentRange.lastIndex(of: "/") else { return nil }
        let totalPart = contentRange[contentRange.index(after: slashIndex)...].trimmingCharacters(in: .whitespaces)
        guard totalPart != "*" else { return nil }
        return Int64(totalPart)
    }

    private static func parseRangeStart(from contentRange: String) -> Int64? {
        guard let dashIndex = contentRange.firstIndex(of: "-") else { return nil }
        let prefix = contentRange[contentRange.startIndex ..< dashIndex]
        guard let spaceIndex = prefix.lastIndex(of: " ") else { return nil }
        return Int64(prefix[prefix.index(after: spaceIndex)...].trimmingCharacters(in: .whitespaces))
    }
}

private final class DownloadHandler: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let downloadId: String
    private weak var owner: SegmentedIPADownloader?

    init(downloadId: String, owner: SegmentedIPADownloader) {
        self.downloadId = downloadId
        self.owner = owner
        super.init()
    }

    private func partOffset(for task: URLSessionTask) -> Int64? {
        guard let description = task.taskDescription else { return nil }
        guard let hashIndex = description.lastIndex(of: "#") else { return nil }
        return Int64(description[description.index(after: hashIndex)...])
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let owner, let offset = partOffset(for: dataTask) else {
            completionHandler(.cancel)
            return
        }
        owner.handleResponse(downloadId: downloadId, offset: offset, response: response, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let owner, let offset = partOffset(for: dataTask) else { return }
        owner.handleData(downloadId: downloadId, offset: offset, data: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let owner, let offset = partOffset(for: task) else { return }
        owner.handleCompletion(downloadId: downloadId, offset: offset, error: error)
    }
}

final class HeaderProbe: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<HTTPURLResponse?, Never>?

    func probe(url: URL, headers: [String: String], allowsSystemProxy: Bool = false) async -> HTTPURLResponse? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.waitsForConnectivity = false
        if !allowsSystemProxy {
            config.connectionProxyDictionary = [
                "HTTPEnable": 0,
                "HTTPSEnable": 0,
                "SOCKSEnable": 0
            ]
        }
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }

        return await withCheckedContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()
            session.dataTask(with: request).resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        completionHandler(.cancel)
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: response as? HTTPURLResponse)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: nil)
    }
}
