import Foundation
import SwiftUI
import Combine

@MainActor
class UnifiedDownloadManager: ObservableObject, @unchecked Sendable {
    static let shared = UnifiedDownloadManager()

    @Published var downloadRequests: [DownloadRequest] = [] {
        didSet { recomputeSortedRequests() }
    }
    @Published var completedRequests: Set<UUID> = []
    @Published var activeDownloads: Set<UUID> = []
    @Published var waitingDownloads: Set<UUID> = []

    @Published private(set) var sortedDownloadRequests: [DownloadRequest] = []

    private func recomputeSortedRequests() {
        let sorted = downloadRequests.sorted { req1, req2 in
            let priority1 = downloadPriority(for: req1)
            let priority2 = downloadPriority(for: req2)
            if priority1 != priority2 {
                return priority1 > priority2
            }
            return req1.createdAt > req2.createdAt
        }
        if sorted.map(\.id) != sortedDownloadRequests.map(\.id) {
            sortedDownloadRequests = sorted
        }
    }

    private func downloadPriority(for request: DownloadRequest) -> Int {
        switch request.runtime.status {
        case .downloading, .waiting, .paused:
            return 2
        case .failed, .cancelled:
            return 1
        case .completed:
            return 0
        }
    }

    var maxConcurrentDownloads: Int = 3

    private let downloadManager = AppStoreDownloadManager.shared
    private let purchaseManager = PurchaseManager.shared

    private var downloadQueue: [DownloadRequest] = []
    private var reservedDestinationPaths: Set<String> = []
    private var persistSequence = 0
    private var requestDestinationPaths: [UUID: String] = [:]
    private var keepAliveActive = false
    private var keepAliveRetryAt = Date.distantPast
    private var isInBackground = false
    private var islandTicker: Timer?
    private var hasRestoredTasks = false
    private var downloadAttempts: [UUID: UUID] = [:]
    private var identityRetries: Set<UUID> = []
    private var authRetryCandidates: Set<UUID> = []

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    private var downloadsDirectory: URL {
        let fm = FileManager.default
        let docs = documentsDirectory
        let downloads = docs.appendingPathComponent("Downloads", isDirectory: true)
        if !fm.fileExists(atPath: downloads.path) {
            try? fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        }
        return downloads
    }

    private func uniqueDestinationURL(bundleId: String, version: String, fallbackName: String = "") -> URL {
        let sanitizedName = fallbackName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base: String
        if bundleId.isEmpty {
            base = sanitizedName.isEmpty ? "App" : sanitizedName
        } else {
            base = bundleId
        }
        let baseName = "\(base)_\(version)"
        let baseURL = downloadsDirectory.appendingPathComponent(baseName).appendingPathExtension("ipa")

        return baseURL
    }

    private func relativePath(for fullPath: String) -> String {
        let docsPath = documentsDirectory.path
        // Path-boundary aware: "/Documents2/x" must not be treated as a child of "/Documents".
        if fullPath.hasPrefix(docsPath + "/") {
            return String(fullPath.dropFirst(docsPath.count + 1))
        }
        return (fullPath as NSString).lastPathComponent
    }

    private func fullPath(for relativePath: String) -> String {
        documentsDirectory.appendingPathComponent(relativePath).path
    }

    private init() {
        _ = DownloadConnectionSettings.defaultValue
        configureSessionMonitoring()
    }

    private func configureSessionMonitoring() {
        Task { @MainActor in
            restoreDownloadTasks()
            restoreBackgroundDownloadHandlers()
            syncDownloadStatus()
            reconcileIslandActivities()
            syncBackgroundKeepAlive()
        }

        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.saveDownloadTasks()
            }
        }

        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.restoreBackgroundDownloadHandlers()
                self.syncDownloadStatus()
                self.saveDownloadTasks()
                self.reconcileIslandActivities()
                self.syncBackgroundKeepAlive()
            }
        }

        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.isInBackground = true
                self.syncBackgroundKeepAlive()
            }
        }

        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.isInBackground = false
                self.syncBackgroundKeepAlive()
            }
        }

        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            // Delivered on the main queue; no Task hop, because the process is about to exit.
            MainActor.assumeIsolated {
                self.saveDownloadTasks(synchronously: true)
            }
        }
    }

    private func restoreSingleDownloadHandler(for request: DownloadRequest, attempt: UUID) {
        let downloadId = request.id.uuidString

        downloadManager.attachHandlers(
            for: downloadId,
            progressHandler: { downloadProgress in
                Task { @MainActor in
                    guard self.isCurrentAttempt(attempt, for: request) else { return }
                    switch request.runtime.status {
                    case .paused, .cancelled, .completed, .failed:
                        return
                    case .waiting, .downloading:
                        break
                    }

                    request.runtime.updateProgress(
                        completed: downloadProgress.bytesDownloaded,
                        total: downloadProgress.totalBytes,
                        speed: downloadProgress.speed
                    )
                    if request.runtime.activeConnections != downloadProgress.activeConnections {
                        request.runtime.activeConnections = downloadProgress.activeConnections
                    }

                    switch downloadProgress.status {
                    case .waiting:
                        request.runtime.transition(to: DownloadStatus.waiting)
                    case .downloading:
                        request.runtime.transition(to: DownloadStatus.downloading)
                    case .paused:
                        request.runtime.transition(to: DownloadStatus.paused)
                        request.runtime.activeConnections = 0
                    case .completed:
                        request.runtime.transition(to: DownloadStatus.completed)
                    case .failed:
                        request.runtime.transition(to: DownloadStatus.failed)
                    case .cancelled:
                        request.runtime.transition(to: DownloadStatus.cancelled)
                    }

                    switch downloadProgress.status {
                    case .completed:
                        self.reportIslandFinish(request)
                    case .failed:
                        self.reportIslandFail(request, cancelled: false)
                    case .cancelled:
                        self.reportIslandFail(request, cancelled: true)
                    default:
                        self.reportIslandProgress(request)
                    }

                }
            },
            completion: { result in
                Task { @MainActor in
                    guard self.isCurrentAttempt(attempt, for: request) else { return }
                    switch request.runtime.status {
                    case .completed, .failed, .cancelled, .paused:
                        return
                    default:
                        break
                    }

                    switch result {
                    case .success(let downloadResult):
                        if self.scheduleIdentityRetryIfNeeded(request: request, result: downloadResult) {
                            self.activeDownloads.remove(request.id)
                            self.processNextInQueue()
                            self.syncBackgroundKeepAlive()
                            return
                        }
                        request.runtime.markCompleted(fileSize: self.completedFileSize(downloadResult))
                        request.runtime.transition(to: DownloadStatus.completed)
                        request.localFilePath = downloadResult.fileURL.path
                        self.completedRequests.insert(request.id)
                        self.saveDownloadTasks()

                    case .failure(let error):
                        request.runtime.error = error.localizedDescription
                        request.runtime.transition(to: DownloadStatus.failed)
                    }

                    if request.runtime.status == .completed {
                        self.reportIslandFinish(request)
                    } else {
                        self.reportIslandFail(request, cancelled: false)
                    }

                    if request.runtime.status == .completed {
                        SoundEffects.play(.success)
                        Haptics.success()
                    } else if request.runtime.status == .failed {
                        SoundEffects.play(.error)
                        Haptics.error()
                    }

                    self.downloadAttempts[request.id] = nil
                    self.activeDownloads.remove(request.id)
                    self.processNextInQueue()
                    self.syncBackgroundKeepAlive()
                }
            }
        )
    }

    private func isCurrentAttempt(_ attempt: UUID?, for request: DownloadRequest) -> Bool {
        guard let attempt else { return false }
        return downloadAttempts[request.id] == attempt
    }

    private func restoreBackgroundDownloadHandlers() {
        downloadManager.restoreBackgroundTasks(
            progressHandler: { [weak self] downloadId, downloadProgress in
                Task { @MainActor in
                    guard let self = self else { return }
                    let uuid = UUID(uuidString: downloadId)
                    guard let request = self.downloadRequests.first(where: { $0.id.uuidString == downloadId || $0.id == uuid }) else {
                        return
                    }
                    // Same guard as the per-attempt handler: a callback already in flight when
                    // the user paused/cancelled must not flip the request back to downloading
                    // and re-take a concurrency slot that nothing will release.
                    switch request.runtime.status {
                    case .paused, .cancelled, .completed, .failed:
                        return
                    case .waiting, .downloading:
                        break
                    }

                    request.runtime.updateProgress(
                        completed: downloadProgress.bytesDownloaded,
                        total: downloadProgress.totalBytes,
                        speed: downloadProgress.speed
                    )
                    if request.runtime.activeConnections != downloadProgress.activeConnections {
                        request.runtime.activeConnections = downloadProgress.activeConnections
                    }
                    request.runtime.transition(to: .downloading)

                    if !self.activeDownloads.contains(request.id) {
                        self.activeDownloads.insert(request.id)
                    }

                    self.syncBackgroundKeepAlive()

                }
            },
            completion: { [weak self] downloadId, result in
                Task { @MainActor in
                    guard let self = self else { return }
                    let uuid = UUID(uuidString: downloadId)
                    guard let request = self.downloadRequests.first(where: { $0.id.uuidString == downloadId || $0.id == uuid }) else {
                        return
                    }

                    guard request.runtime.status != .completed,
                          request.runtime.status != .failed,
                          request.runtime.status != .cancelled else {
                        return
                    }

                    switch result {
                    case .success(let downloadResult):
                        if self.scheduleIdentityRetryIfNeeded(request: request, result: downloadResult) {
                            self.activeDownloads.remove(request.id)
                            self.processNextInQueue()
                            self.syncBackgroundKeepAlive()
                            return
                        }
                        request.runtime.markCompleted(fileSize: self.completedFileSize(downloadResult))
                        request.runtime.transition(to: .completed)
                        request.localFilePath = downloadResult.fileURL.path
                        self.completedRequests.insert(request.id)

                    case .failure(let error):
                        request.runtime.error = error.localizedDescription
                        request.runtime.transition(to: .failed)
                    }

                    if request.runtime.status == .completed {
                        self.reportIslandFinish(request)
                    } else {
                        self.reportIslandFail(request, cancelled: false)
                    }

                    if request.runtime.status == .completed {
                        SoundEffects.play(.success)
                        Haptics.success()
                    } else if request.runtime.status == .failed {
                        SoundEffects.play(.error)
                        Haptics.error()
                    }

                    self.activeDownloads.remove(request.id)
                    self.processNextInQueue()
                    self.syncBackgroundKeepAlive()
                    self.saveDownloadTasks()
                }
            }
        )
    }

    private var geniePendingEmerges: Set<UUID> = []

    func consumeGenieEmerge(for id: UUID) -> Bool {
        geniePendingEmerges.remove(id) != nil
    }

    func requestGenieEmerge(for id: UUID) {
        geniePendingEmerges.insert(id)
    }

    func addDownload(
        bundleIdentifier: String,
        name: String,
        version: String,
        identifier: Int,
        iconURL: String? = nil,
        versionId: String? = nil,
        price: Double? = nil,
        currency: String? = nil,
        isTestFlight: Bool = false,
        recreateIfFinished: Bool = false
    ) -> UUID {
        if let existing = downloadRequests.first(where: {
            $0.bundleIdentifier == bundleIdentifier
                && $0.version == version
                && $0.package.isTestFlight == isTestFlight
                && (bundleIdentifier.isEmpty ? $0.name == name : true)
        }) {

            if !(recreateIfFinished && existing.runtime.status == .completed) {
                return existing.id
            }
        }

        let package = DownloadArchive(
            bundleIdentifier: bundleIdentifier,
            name: name,
            version: version,
            identifier: identifier,
            iconURL: iconURL,
            price: price,
            currency: currency,
            isTestFlight: isTestFlight
        )

        let request = DownloadRequest(
            bundleIdentifier: bundleIdentifier,
            version: version,
            name: name,
            package: package,
            versionId: versionId
        )

        downloadRequests.append(request)
        geniePendingEmerges.insert(request.id)
        DiagnosticsLog.log("download add id=\(request.id.uuidString) tf=\(isTestFlight) bundle=\(bundleIdentifier) ver=\(version) count=\(downloadRequests.count)")
        return request.id
    }

    func deleteDownload(request: DownloadRequest) {
        let wasActive = activeDownloads.contains(request.id)
        downloadAttempts[request.id] = nil
        if request.runtime.status == .downloading || request.runtime.status == .waiting {
            request.runtime.transition(to: .cancelled)
        }
        if request.package.isTestFlight {
            TestFlightDownloadManager.shared.cancelUnifiedDownload(taskID: request.id)
        }
        downloadManager.purgeDownloadArtifacts(downloadId: request.id.uuidString)
        IslandActivityManager.shared.end(key: islandKey(for: request), removeSnapshot: true)
        IslandIconStore.remove(forKey: islandKey(for: request))
        if let index = downloadRequests.firstIndex(where: { $0.id == request.id }) {
            downloadRequests.remove(at: index)
        }
        if let queueIndex = downloadQueue.firstIndex(where: { $0.id == request.id }) {
            downloadQueue.remove(at: queueIndex)
        }
        if let destPath = requestDestinationPaths[request.id] {
            reservedDestinationPaths.remove(destPath)
            requestDestinationPaths.removeValue(forKey: request.id)
        }
        if let localPath = request.localFilePath {
            reservedDestinationPaths.remove(localPath)
        }
        activeDownloads.remove(request.id)
        completedRequests.remove(request.id)
        waitingDownloads.remove(request.id)
        if wasActive {
            processNextInQueue()
        }
        syncBackgroundKeepAlive()
        // Persist now: the next save would otherwise only happen on some later state
        // change, and a crash before that resurrects the deleted entry on launch.
        saveDownloadTasks()
    }

    func startDownload(for request: DownloadRequest) {
        guard request.runtime.status != .completed else {
            return
        }

        guard !activeDownloads.contains(request.id),
              !waitingDownloads.contains(request.id) else {
            return
        }

        if activeDownloads.count >= maxConcurrentDownloads {
            request.runtime.transition(to: DownloadStatus.waiting)
            waitingDownloads.insert(request.id)
            downloadQueue.append(request)
            syncBackgroundKeepAlive()
            return
        }

        let wasPaused = request.runtime.status == DownloadStatus.paused
        let savedCompletedBytes = request.runtime.completedBytes
        let attempt = UUID()
        downloadAttempts[request.id] = attempt

        activeDownloads.insert(request.id)
        request.runtime.transition(to: DownloadStatus.downloading)
        request.runtime.error = nil
        request.runtime.isAuthFailure = false
        request.runtime.beginTask(resumeBytes: savedCompletedBytes)

        IslandActivityManager.shared.allowRecreate(key: islandKey(for: request))
        reportIslandProgress(request)
        syncBackgroundKeepAlive()

        Task {
            let downloadId = request.id.uuidString
            let hasBackgroundTask = await self.downloadManager.hasBackgroundTask(for: downloadId)
            let hasSuspendedTasks = self.downloadManager.hasSuspendedTasks(for: downloadId)
            if hasBackgroundTask || hasSuspendedTasks || self.downloadManager.hasActiveDownload(for: downloadId) {
                await MainActor.run {
                    guard self.isCurrentAttempt(attempt, for: request) else { return }
                    if hasSuspendedTasks || wasPaused {
                        self.downloadManager.resumeDownload(downloadId: downloadId)
                    }
                    self.restoreSingleDownloadHandler(for: request, attempt: attempt)
                }
                return
            }
            guard let account = AppStore.this.selectedAccount else {
                await MainActor.run {
                    request.runtime.isAuthFailure = true
                    request.runtime.error = "session_err_no_account".localized
                    request.runtime.transition(to: DownloadStatus.failed)
                    self.activeDownloads.remove(request.id)
                    self.syncBackgroundKeepAlive()
                }
                self.processNextInQueue()
                return
            }

            AuthenticationManager.shared.ensureDownloadCookies(for: account)

            let storeAccount = Account(
                name: account.email,
                email: account.email,
                firstName: account.firstName,
                lastName: account.lastName,
                passwordToken: account.storeResponse.passwordToken,
                directoryServicesIdentifier: account.storeResponse.directoryServicesIdentifier,
                dsPersonId: account.storeResponse.directoryServicesIdentifier,
                cookies: account.cookies,
                countryCode: account.countryCode,
                pod: account.pod,
                storeResponse: account.storeResponse,
                deviceGUID: account.deviceGUID,
                hsc: account.hsc,
                adsid: account.adsid,
                idmsToken: account.idmsToken,
                kbsync: account.kbsync
            )

            let isValid = await AuthenticationManager.shared.validateAccount(storeAccount)
            if !isValid {
                await MainActor.run {
                    request.runtime.isAuthFailure = true
                    request.runtime.error = "session_err_expired".localized
                    request.runtime.transition(to: DownloadStatus.failed)
                    self.activeDownloads.remove(request.id)
                    self.syncBackgroundKeepAlive()
                }
                self.processNextInQueue()
                return
            }

            if request.runtime.status == DownloadStatus.cancelled || request.runtime.status == DownloadStatus.paused {
                _ = await MainActor.run {
                    self.activeDownloads.remove(request.id)
                    self.syncBackgroundKeepAlive()
                }
                self.processNextInQueue()
                return
            }

            let purchaseResult = await purchaseManager.purchaseAppIfNeeded(
                appIdentifier: String(request.package.identifier),
                account: storeAccount,
                countryCode: account.countryCode,
                isFree: request.package.isFree
            )

            switch purchaseResult {
            case .success(let purchase):
                let ownershipSongList = purchase.downloadSongList ?? []
                var prefetchedSongList: [[String: Any]]? = nil
                let effectiveVersionId: String?
                if let v = request.versionId, !v.isEmpty {
                    effectiveVersionId = v
                    if let first = ownershipSongList.first,
                       let ownedVersionId = Self.songVersionId(fromRawMetadata: first["metadata"]),
                       ownedVersionId == v {
                        prefetchedSongList = ownershipSongList
                    }
                } else if let first = ownershipSongList.first {
                    prefetchedSongList = ownershipSongList
                    effectiveVersionId = Self.songVersionId(fromRawMetadata: first["metadata"])
                } else {
                    do {
                        let dlResp = try await StoreRequest.shared.download(
                            appIdentifier: String(request.package.identifier),
                            account: storeAccount,
                            appVersion: nil
                        )
                        if let firstSong = dlResp.songList.first {
                            let latestId = firstSong.metadata.softwareVersionExternalIdentifier
                            effectiveVersionId = latestId.isEmpty ? nil : latestId
                        } else {
                            effectiveVersionId = nil
                        }
                    } catch {
                        effectiveVersionId = nil
                    }
                }

                if effectiveVersionId != request.versionId {
                    request.versionId = effectiveVersionId
                }

                if request.runtime.status == DownloadStatus.cancelled || request.runtime.status == DownloadStatus.paused {
                    _ = await MainActor.run { self.activeDownloads.remove(request.id) }
                    self.processNextInQueue()
                    return
                }

                proceedWithDownload(
                    for: request,
                    storeAccount: storeAccount,
                    prefetchedSongList: prefetchedSongList
                )
            case .failure(let error):
                await MainActor.run {
                    request.runtime.error = error.localizedDescription
                    request.runtime.transition(to: DownloadStatus.failed)
                    self.activeDownloads.remove(request.id)
                    self.syncBackgroundKeepAlive()
                }
                self.processNextInQueue()
            }
        }
    }

    private static func songVersionId(fromRawMetadata metadata: Any?) -> String? {
        guard let metadataDict = metadata as? [String: Any] else { return nil }
        let raw = metadataDict["softwareVersionExternalIdentifier"]
        if let n = raw as? Int { return String(n) }
        if let n = raw as? Int64 { return String(n) }
        if let s = raw as? String, !s.isEmpty { return s }
        return nil
    }

    private func proceedWithDownload(
        for request: DownloadRequest,
        storeAccount: Account,
        prefetchedSongList: [[String: Any]]? = nil
    ) {
        guard let attempt = downloadAttempts[request.id] else { return }

        let bundleId = request.package.bundleIdentifier
        let version = request.version
        var destinationURL = uniqueDestinationURL(
            bundleId: bundleId,
            version: version,
            fallbackName: request.package.name
        )
        // Another active request already claims this exact path (same bundle+version
        // recreated while the old one still runs) — don't let both write one file.
        if destinationURL.path != requestDestinationPaths[request.id],
           reservedDestinationPaths.contains(destinationURL.path) {
            let stem = destinationURL.deletingPathExtension().lastPathComponent
            var index = 2
            repeat {
                destinationURL = downloadsDirectory
                    .appendingPathComponent("\(stem)-\(index)")
                    .appendingPathExtension("ipa")
                index += 1
            } while reservedDestinationPaths.contains(destinationURL.path)
        }

        reservedDestinationPaths.insert(destinationURL.path)
        requestDestinationPaths[request.id] = destinationURL.path

        downloadManager.downloadApp(
            appIdentifier: String(request.package.identifier),
            account: storeAccount,
            destinationURL: destinationURL,
            appVersion: request.versionId,
            downloadId: request.id.uuidString,
            prefetchedSongList: prefetchedSongList,
            maxConnections: request.maxConnections,
            progressHandler: { downloadProgress in
                Task { @MainActor in
                    guard self.isCurrentAttempt(attempt, for: request) else { return }
                    switch request.runtime.status {
                    case .paused, .cancelled, .completed, .failed:
                        return
                    case .waiting, .downloading:
                        break
                    }

                    request.runtime.updateProgress(
                        completed: downloadProgress.bytesDownloaded,
                        total: downloadProgress.totalBytes,
                        speed: downloadProgress.speed
                    )
                    if request.runtime.activeConnections != downloadProgress.activeConnections {
                        request.runtime.activeConnections = downloadProgress.activeConnections
                    }

                    switch downloadProgress.status {
                    case .waiting:
                        request.runtime.transition(to: DownloadStatus.waiting)
                    case .downloading:
                        request.runtime.transition(to: DownloadStatus.downloading)
                    case .paused:
                        request.runtime.transition(to: DownloadStatus.paused)
                        request.runtime.activeConnections = 0
                    case .completed:
                        request.runtime.transition(to: DownloadStatus.completed)
                    case .failed:
                        request.runtime.transition(to: DownloadStatus.failed)
                    case .cancelled:
                        request.runtime.transition(to: DownloadStatus.cancelled)
                    }

                    switch downloadProgress.status {
                    case .completed:
                        self.reportIslandFinish(request)
                    case .failed:
                        self.reportIslandFail(request, cancelled: false)
                    case .cancelled:
                        self.reportIslandFail(request, cancelled: true)
                    default:
                        self.reportIslandProgress(request)
                    }

                }
            },
            completion: { result in
                Task { @MainActor in
                    guard self.isCurrentAttempt(attempt, for: request) else { return }

                    switch result {
                    case .success:
                        if request.runtime.status == .completed { return }
                    case .failure:
                        switch request.runtime.status {
                        case .completed, .failed, .cancelled, .paused:
                            return
                        case .waiting, .downloading:
                            break
                        }
                    }

                    self.downloadAttempts[request.id] = nil

                    switch result {
                    case .success(let downloadResult):

                        if self.scheduleIdentityRetryIfNeeded(request: request, result: downloadResult) {
                            self.reservedDestinationPaths.remove(downloadResult.fileURL.path)
                            self.requestDestinationPaths.removeValue(forKey: request.id)
                            self.activeDownloads.remove(request.id)
                            self.processNextInQueue()
                            self.syncBackgroundKeepAlive()
                            return
                        }

                        request.runtime.markCompleted(fileSize: self.completedFileSize(downloadResult))
                        request.runtime.transition(to: DownloadStatus.completed)
                        self.authRetryCandidates.remove(request.id)

                        request.localFilePath = downloadResult.fileURL.path
                        self.completedRequests.insert(request.id)
                        self.reservedDestinationPaths.remove(downloadResult.fileURL.path)
                        self.requestDestinationPaths.removeValue(forKey: request.id)

                        self.saveDownloadTasks()

                    case .failure(let error):
                        self.reservedDestinationPaths.remove(destinationURL.path)
                        self.requestDestinationPaths.removeValue(forKey: request.id)
                        if error.isHTTPAuthFailure, !self.authRetryCandidates.contains(request.id) {
                            self.authRetryCandidates.insert(request.id)
                            DiagnosticsLog.log("download \(request.id) HTTP 401/403, retry once with fresh URL")
                            request.runtime.transition(to: DownloadStatus.waiting)
                            self.activeDownloads.remove(request.id)
                            self.startDownload(for: request)
                            return
                        }
                        self.authRetryCandidates.remove(request.id)
                        request.runtime.isAuthFailure = error.isHTTPAuthFailure
                        request.runtime.error = error.isHTTPAuthFailure
                            ? "session_err_expired".localized
                            : error.localizedDescription
                        request.runtime.transition(to: DownloadStatus.failed)
                    }

                    if request.runtime.status == .completed {
                        self.reportIslandFinish(request)
                    } else {
                        self.reportIslandFail(request, cancelled: false)
                    }

                    if request.runtime.status == .completed {
                        SoundEffects.play(.success)
                        Haptics.success()
                    } else if request.runtime.status == .failed {
                        SoundEffects.play(.error)
                        Haptics.error()
                    }

                    self.activeDownloads.remove(request.id)
                    self.processNextInQueue()
                    self.syncBackgroundKeepAlive()
                }
            }
        )
    }

    @discardableResult
    private func scheduleIdentityRetryIfNeeded(request: DownloadRequest,
                                               result: DownloadResult) -> Bool {
        let scan = SinfInspector.scan(ipaURL: result.fileURL)
        guard scan.isGenericOnly,
              !identityRetries.contains(request.id),
              DeviceSerial.resolve() != nil || StoreIdentityOverride.deviceUDID != nil else {
            return false
        }
        identityRetries.insert(request.id)
        DiagnosticsLog.log("generic license detected, auto re-download with device identity: \(request.package.identifier)")
        try? FileManager.default.removeItem(at: result.fileURL)
        request.localFilePath = nil
        request.runtime.error = "dl_notice_generic_license_retry".localized
        request.runtime.transition(to: .waiting)
        completedRequests.remove(request.id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, request.runtime.status == .waiting else { return }
            self.startDownload(for: request)
        }
        return true
    }

    private func completedFileSize(_ result: DownloadResult) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: result.fileURL.path)
        if let size = (attributes?[.size] as? NSNumber)?.int64Value, size > 0 {
            return size
        }
        return result.fileSize
    }

    private func processNextInQueue() {
        guard !downloadQueue.isEmpty else { return }
        guard activeDownloads.count < maxConcurrentDownloads else { return }

        let nextRequest = downloadQueue.removeFirst()
        waitingDownloads.remove(nextRequest.id)

        if nextRequest.package.isTestFlight {
            nextRequest.runtime.transition(to: .downloading)
            nextRequest.runtime.resumeTransfer()
            activeDownloads.insert(nextRequest.id)
            reportIslandProgress(nextRequest)
            syncBackgroundKeepAlive()
            TestFlightDownloadManager.shared.resumeUnifiedDownload(
                taskID: nextRequest.id,
                bundle: nextRequest.package.bundleIdentifier
            )
            return
        }
        startDownload(for: nextRequest)
    }

    func cancelDownload(request: DownloadRequest) {
        SoundEffects.play(.fall)
        if let index = downloadQueue.firstIndex(where: { $0.id == request.id }) {
            downloadQueue.remove(at: index)
        }
        waitingDownloads.remove(request.id)
        downloadAttempts[request.id] = nil

        if activeDownloads.contains(request.id) {
            if request.package.isTestFlight {
                TestFlightDownloadManager.shared.cancelUnifiedDownload(taskID: request.id)
            } else {
                downloadManager.cancelDownload(downloadId: request.id.uuidString)
            }
            activeDownloads.remove(request.id)
            processNextInQueue()
        } else {
            if request.package.isTestFlight {
                TestFlightDownloadManager.shared.cancelUnifiedDownload(taskID: request.id)
            } else {
                downloadManager.cancelDownload(downloadId: request.id.uuidString)
            }
        }

        request.runtime.transition(to: DownloadStatus.cancelled)
        request.runtime.activeConnections = 0
        request.runtime.error = nil
        request.runtime.isAuthFailure = false
        authRetryCandidates.remove(request.id)
        identityRetries.remove(request.id)
        reportIslandFail(request, cancelled: true)
        saveDownloadTasks()
        syncBackgroundKeepAlive()
    }

    func pauseDownload(request: DownloadRequest) {
        SoundEffects.play(.fall)
        if waitingDownloads.contains(request.id) {
            if let index = downloadQueue.firstIndex(where: { $0.id == request.id }) {
                downloadQueue.remove(at: index)
            }
            waitingDownloads.remove(request.id)
            request.runtime.transition(to: DownloadStatus.paused)
            request.runtime.activeConnections = 0
            reportIslandProgress(request)
            saveDownloadTasks()
            syncBackgroundKeepAlive()
            return
        }

        if request.package.isTestFlight {
            guard request.runtime.status == DownloadStatus.downloading else { return }
            TestFlightDownloadManager.shared.pauseUnifiedDownload(taskID: request.id)
            request.runtime.transition(to: DownloadStatus.paused)
            request.runtime.activeConnections = 0
            request.runtime.pauseTransfer()
            activeDownloads.remove(request.id)
            reportIslandProgress(request)
            processNextInQueue()
            saveDownloadTasks()
            syncBackgroundKeepAlive()
            return
        }

        if activeDownloads.contains(request.id) {
            downloadManager.pauseDownload(downloadId: request.id.uuidString)
            request.runtime.transition(to: DownloadStatus.paused)
            request.runtime.activeConnections = 0
            request.runtime.pauseTransfer()
            activeDownloads.remove(request.id)
            reportIslandProgress(request)
            processNextInQueue()
            saveDownloadTasks()
            syncBackgroundKeepAlive()
        }
    }

    func resumeDownload(request: DownloadRequest) {
        SoundEffects.play(.rise)
        guard request.runtime.status == DownloadStatus.paused ||
              request.runtime.status == DownloadStatus.failed ||
              request.runtime.status == DownloadStatus.cancelled else { return }

        request.runtime.error = nil
        request.runtime.isAuthFailure = false
        authRetryCandidates.remove(request.id)
        if request.package.isTestFlight {
            if activeDownloads.count >= maxConcurrentDownloads {
                request.runtime.transition(to: DownloadStatus.waiting)
                waitingDownloads.insert(request.id)
                downloadQueue.append(request)
                saveDownloadTasks()
                syncBackgroundKeepAlive()
                return
            }
            request.runtime.transition(to: .downloading)
            request.runtime.resumeTransfer()
            activeDownloads.insert(request.id)
            reportIslandProgress(request)
            syncBackgroundKeepAlive()
            TestFlightDownloadManager.shared.resumeUnifiedDownload(
                taskID: request.id,
                bundle: request.package.bundleIdentifier
            )
            return
        }
        startDownload(for: request)
    }

    func beginTestFlightTask(taskID: UUID) {
        guard let request = downloadRequests.first(where: { $0.id == taskID }) else { return }
        DiagnosticsLog.log("download tf begin id=\(taskID.uuidString) bundle=\(request.package.bundleIdentifier) count=\(downloadRequests.count)")
        activeDownloads.insert(taskID)
        IslandActivityManager.shared.allowRecreate(key: islandKey(for: request))
        reportIslandProgress(request)
        syncBackgroundKeepAlive()
    }

    func finishTestFlightTask(taskID: UUID) {
        guard let request = downloadRequests.first(where: { $0.id == taskID }) else { return }
        activeDownloads.remove(taskID)
        reportIslandFinish(request)
        processNextInQueue()
        syncBackgroundKeepAlive()
    }

    func cancelTestFlightTask(taskID: UUID) {
        guard downloadRequests.contains(where: { $0.id == taskID }) else { return }
        activeDownloads.remove(taskID)
        saveDownloadTasks()
        processNextInQueue()
        syncBackgroundKeepAlive()
    }

    func failTestFlightTask(taskID: UUID) {
        guard let request = downloadRequests.first(where: { $0.id == taskID }) else { return }
        activeDownloads.remove(taskID)
        reportIslandFail(request, cancelled: false)
        processNextInQueue()
        syncBackgroundKeepAlive()
    }

    private func syncBackgroundKeepAlive() {
        let isBusy = !activeDownloads.isEmpty || !waitingDownloads.isEmpty

        if keepAliveActive, !isBusy || !isInBackground || !InstallKeepAlive.shared.isActive {
            keepAliveActive = false
            keepAliveRetryAt = Date().addingTimeInterval(30)
            InstallKeepAlive.shared.stop("download")
        }

        if isBusy, isInBackground, !keepAliveActive, Date() >= keepAliveRetryAt {
            keepAliveActive = true
            InstallKeepAlive.shared.start("download")
        }

        if isBusy {
            startIslandTicker()
            syncIslandProgress()
        } else {
            stopIslandTicker()
        }
    }

    private func reportIslandProgress(_ request: DownloadRequest) {
        guard request.runtime.status != .completed else { return }
        guard !InstallLog.insideLiveContainer else { return }

        let status: String
        let phase: String
        switch request.runtime.status {
        case .waiting:
            status = "running"
            phase = "download_waiting".localized
        case .paused:
            status = "paused"
            phase = "download_paused".localized
        case .failed:
            status = "failed"
            phase = "failed".localized
        case .cancelled:
            status = "cancelled"
            phase = "decrypt_state_cancelled".localized
        default:
            status = "running"
            phase = "downloading".localized
        }

        let barDates = Self.islandBarDates(for: request.runtime)
        IslandActivityManager.shared.start(
            key: islandKey(for: request),
            kind: IslandTaskKind.download,
            title: request.package.name,
            phase: phase,
            detail: request.runtime.speed,
            progress: request.runtime.progressValue,
            remaining: Self.islandRemaining(request.runtime.remainingTime),
            status: status,
            curve: Self.islandCurve(for: request.runtime),
            progressBarStart: barDates?.start,
            progressBarEnd: barDates?.end,
            iconFile: Self.islandIconFile(for: request)
        )
    }

    private static func islandIconFile(for request: DownloadRequest) -> String? {
        let key = IslandTaskKey.download(request.id)
        IslandIconStore.prepare(forKey: key, iconURLString: request.package.iconURL)
        return IslandIconStore.hasIcon(forKey: key) ? IslandIconStore.fileName(forKey: key) : nil
    }

    private static func islandBarDates(for runtime: DownloadRuntime) -> (start: Date, end: Date)? {
        guard runtime.status == .downloading else { return nil }
        let remaining = runtime.remainingTime
        let progress = runtime.progressValue
        guard remaining.isFinite, remaining > 0, progress > 0.001, progress < 0.999 else { return nil }
        let end = Date().addingTimeInterval(remaining)
        let total = remaining / (1 - progress)
        return (end.addingTimeInterval(-total), end)
    }

    private static func islandCurve(for runtime: DownloadRuntime) -> IslandCurveSnapshot? {
        let samples = runtime.speedSamples
        guard samples.count >= 2 else { return nil }
        let denominator = runtime.totalBytes > 0
            ? Double(runtime.totalBytes)
            : Double(max(runtime.completedBytes, samples.last?.bytes ?? 0, 1))
        guard denominator > 0 else { return nil }

        func xFraction(_ bytes: Int64) -> Double {
            min(max(Double(bytes) / denominator, 0), 1)
        }

        let maxPoints = 48
        let step = max(1, samples.count / maxPoints)
        var picked: [IslandCurvePoint] = []
        var index = 0
        while index < samples.count {
            let sample = samples[index]
            picked.append(IslandCurvePoint(x: xFraction(sample.bytes), speed: max(0, sample.speed)))
            index += step
        }
        if let last = samples.last, picked.last?.x != xFraction(last.bytes) {
            picked.append(IslandCurvePoint(x: xFraction(last.bytes), speed: max(0, last.speed)))
        }

        if runtime.status == .downloading, runtime.metrics.instantSpeed > 1 {
            let head = IslandCurvePoint(
                x: xFraction(runtime.completedBytes),
                speed: max(0, runtime.metrics.instantSpeed)
            )
            if let last = picked.last, abs(last.x - head.x) < 0.005, abs(last.speed - head.speed) < 1024 {
                picked[picked.count - 1] = head
            } else {
                picked.append(head)
            }
        }
        guard picked.count >= 2 else { return nil }

        let average = max(0, runtime.metrics.averageSpeed)
        let peak = max(0, runtime.metrics.peakSpeed)
        let hud = "kline_hud_title".localized(
            average > 1 ? TransferFormat.speed(average) : "--",
            peak > 1 ? TransferFormat.speed(peak) : "--"
        )
        return IslandCurveSnapshot(points: picked, avgSpeed: average, peakSpeed: peak, hud: hud)
    }

    private func reportIslandFinish(_ request: DownloadRequest) {
        IslandActivityManager.shared.finish(key: islandKey(for: request), detail: request.package.name)
    }

    private func reportIslandFail(_ request: DownloadRequest, cancelled: Bool) {
        IslandActivityManager.shared.fail(
            key: islandKey(for: request),
            reason: cancelled ? "" : (request.runtime.error ?? ""),
            cancelled: cancelled
        )
    }

    private func reconcileIslandActivities() {
        let keys = Set(downloadRequests.map { islandKey(for: $0) })
        IslandActivityManager.shared.endOrphanedDownloadActivities(validKeys: keys)

        for request in downloadRequests {
            let key = islandKey(for: request)
            guard IslandActivityManager.shared.hasActivity(key: key) else { continue }
            switch request.runtime.status {
            case .completed:
                IslandActivityManager.shared.finish(key: key)
            case .failed:
                IslandActivityManager.shared.fail(key: key, reason: request.runtime.error ?? "")
            case .cancelled:
                IslandActivityManager.shared.fail(key: key, reason: "", cancelled: true)
            default:
                reportIslandProgress(request)
            }
        }
    }

    private func startIslandTicker() {
        guard islandTicker == nil else { return }
        guard !InstallLog.insideLiveContainer else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.syncIslandProgress()
                Self.logWindowInsetIfNeeded()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        islandTicker = timer
    }

    private func stopIslandTicker() {
        islandTicker?.invalidate()
        islandTicker = nil
    }

    @MainActor
    private static func logWindowInsetIfNeeded() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.isKeyWindow {
                let root = window.rootViewController
                let rootFrame = root?.view.frame ?? .zero
                let insets = root?.view.safeAreaInsets ?? .zero
                let additional = root?.additionalSafeAreaInsets ?? .zero
                let inset = abs(rootFrame.origin.y) > 1 || abs(rootFrame.origin.x) > 1
                    || abs(rootFrame.height - window.bounds.height) > 1
                    || abs(rootFrame.width - window.bounds.width) > 1
                if inset {
                    DiagnosticsLog.log("window inset w=\(window.bounds) root=\(rootFrame) safe=\(insets) add=\(additional)")
                }
            }
        }
    }

    private func syncIslandProgress() {
        for request in downloadRequests where activeDownloads.contains(request.id) {
            reportIslandProgress(request)
        }
    }

    private func islandKey(for request: DownloadRequest) -> String {
        IslandTaskKey.download(request.id)
    }

    private static func islandRemaining(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "" }
        // Int32(Double) traps on overflow; a multi-GB remainder over a ~1 B/s trickle
        // average can exceed Int32.max.
        let capped = min(seconds.rounded(), TimeInterval(Int32.max))
        return islandDurationString(Int32(capped))
    }

    var queuePosition: (Int, Int) {
        let waiting = downloadQueue.count
        let active = activeDownloads.count
        return (active, waiting)
    }
}

struct DownloadArchive {
    let bundleIdentifier: String
    let name: String
    let version: String
    let identifier: Int
    let iconURL: String?
    let description: String?
    let price: Double?
    let currency: String?
    let isTestFlight: Bool

    var isFree: Bool { (price ?? 0.0) == 0.0 }

    init(bundleIdentifier: String, name: String, version: String, identifier: Int = 0, iconURL: String? = nil, description: String? = nil, price: Double? = nil, currency: String? = nil, isTestFlight: Bool = false) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.version = version
        self.identifier = identifier
        self.iconURL = iconURL
        self.description = description
        self.price = price
        self.currency = currency
        self.isTestFlight = isTestFlight
    }
}

class DownloadRuntime: ObservableObject {
    struct SpeedSample: Sendable, Codable {
        let time: TimeInterval
        let bytes: Int64
        let speed: Double
        var elapsed: TimeInterval? = nil
    }

    @Published var status: DownloadStatus = DownloadStatus.waiting {
        didSet { if oldValue != status { persistCurve(force: true) } }
    }

    func transition(to next: DownloadStatus, file: StaticString = #fileID, line: UInt = #line) {
        guard status != next else { return }
        if !status.acceptsTransition(to: next) {
            NSLog("[DownloadStatus] illegal \(status.rawValue) -> \(next.rawValue) at \(file):\(line)")
        }
        status = next
    }
    @Published var speed: String = ""
    @Published var error: String?
    @Published var isAuthFailure: Bool = false
    @Published var activeConnections: Int = 0
    @Published private(set) var metrics = DownloadMetrics()

    var curveIdentifier: String?
    private(set) var speedSamples: [SpeedSample] = []
    private var sessionStartBytes: Int64 = 0
    private var activeSeconds: TimeInterval = 0
    private var lastTick: TimeInterval?
    private var lastBytes: Int64 = 0
    private var lastSampleElapsed: TimeInterval = 0
    private var emaSpeed: Double = 0
    private var peakSpeed: Double = 0
    private var sessionActive = false
    private var hasStarted = false
    private var samplesSincePersist = 0
    private var lastMetricsPublish: TimeInterval = 0

    var completedBytes: Int64 { metrics.completedBytes }
    var totalBytes: Int64 { metrics.totalBytes }
    var progressValue: Double { metrics.progress }
    var bytesPerSecond: Double { metrics.instantSpeed }
    var remainingTime: TimeInterval { metrics.remainingTime }
    var isSessionStarted: Bool { hasStarted }

    @MainActor
    func applyStoredSamples(_ list: [SpeedSample]) {
        guard !hasStarted, speedSamples.isEmpty, !list.isEmpty else { return }
        speedSamples = list
        if let first = list.first, let last = list.last {
            let firstElapsed = first.elapsed ?? 0
            let lastElapsed = last.elapsed ?? 0
            activeSeconds = max(0, lastElapsed)
            peakSpeed = list.map { max(0, $0.speed) }.max() ?? 0
            var next = metrics
            next.elapsed = activeSeconds
            next.peakSpeed = peakSpeed
            if lastElapsed > firstElapsed, last.bytes > first.bytes {
                next.averageSpeed = Double(last.bytes - first.bytes) / (lastElapsed - firstElapsed)
            }
            metrics = next
        }
        objectWillChange.send()
    }

    @MainActor
    func beginTask(resumeBytes: Int64) {
        let resume = max(0, resumeBytes)
        hasStarted = true
        sessionActive = false
        sessionStartBytes = resume
        activeSeconds = 0
        lastTick = nil
        lastBytes = resume
        lastSampleElapsed = 0
        emaSpeed = 0
        peakSpeed = 0
        speedSamples.removeAll()
        speed = ""
        let total = resume > 0 ? metrics.totalBytes : 0
        metrics = DownloadMetrics(completedBytes: resume, totalBytes: total)
    }

    @MainActor
    func pauseTransfer() {
        sessionActive = false
        speed = ""
        var next = metrics
        next.instantSpeed = 0
        next.averageSpeed = averageSpeed(for: next)
        next.remainingTime = 0
        emaSpeed = 0
        if next != metrics { metrics = next }
    }

    @MainActor
    func resumeTransfer() {
        sessionActive = false
        lastTick = nil
        lastBytes = metrics.completedBytes
    }

    @MainActor
    func restoreMetrics(completed: Int64, total: Int64, speedText: String) {
        let completedValue = max(0, completed)
        let totalValue = max(0, total)
        sessionActive = false
        sessionStartBytes = completedValue
        activeSeconds = 0
        lastTick = nil
        lastBytes = completedValue
        lastSampleElapsed = 0
        emaSpeed = 0
        peakSpeed = 0
        var next = DownloadMetrics(completedBytes: completedValue, totalBytes: totalValue)
        next.elapsed = metrics.elapsed
        next.peakSpeed = metrics.peakSpeed
        next.averageSpeed = metrics.averageSpeed
        metrics = next
        speed = speedText
    }

    @MainActor
    func updateProgress(completed: Int64, total: Int64, speed: Double = 0) {
        let now = ProcessInfo.processInfo.systemUptime
        let completedValue = max(0, completed)
        let totalValue = max(0, total)

        if !sessionActive {
            sessionActive = true
            lastTick = now
            lastBytes = completedValue
            if activeSeconds == 0 && sessionStartBytes > completedValue {
                sessionStartBytes = completedValue
            }
        }

        let dt = lastTick.map { now - $0 } ?? 0
        let delta = completedValue - lastBytes
        if dt >= 0.05, dt <= 8, delta >= 0 {
            activeSeconds += dt
            let measured = Double(delta) / dt
            let candidate = speed > 0 ? speed : measured
            if candidate.isFinite, candidate >= 0 {
                if speed > 0 {
                    emaSpeed = candidate
                } else if emaSpeed > 0 {
                    emaSpeed = emaSpeed * 0.72 + candidate * 0.28
                } else {
                    emaSpeed = candidate
                }
                peakSpeed = max(peakSpeed, emaSpeed)
            }
            lastTick = now
            lastBytes = completedValue
        } else if dt > 8 || delta < 0 {
            lastTick = now
            lastBytes = completedValue
            emaSpeed = max(0, speed)
        }

        let shouldSample = activeSeconds - lastSampleElapsed >= 0.1 || speedSamples.isEmpty
        if shouldSample {
            speedSamples.append(SpeedSample(
                time: Date().timeIntervalSince1970,
                bytes: completedValue,
                speed: max(0, emaSpeed),
                elapsed: activeSeconds
            ))
            lastSampleElapsed = activeSeconds
            let overflow = speedSamples.count - 12000
            if overflow > 0 {
                speedSamples.removeFirst(overflow)
            }
        }

        var next = DownloadMetrics(
            completedBytes: completedValue,
            totalBytes: totalValue > 0 ? totalValue : metrics.totalBytes,
            instantSpeed: emaSpeed,
            peakSpeed: peakSpeed,
            elapsed: activeSeconds
        )
        next.averageSpeed = averageSpeed(for: next)
        next.remainingTime = remainingTime(for: next)
        let nowPublish = Date().timeIntervalSince1970
        let reachedEnd = totalValue > 0 && completedValue >= totalValue
        if nowPublish - lastMetricsPublish >= 1.0 / 30.0 || reachedEnd || metrics.totalBytes == 0 {
            lastMetricsPublish = nowPublish
            if next != metrics { metrics = next }

            let speedText = emaSpeed > 0 ? TransferFormat.speed(emaSpeed) : ""
            if self.speed != speedText { self.speed = speedText }
        }

        if shouldSample {
            persistCurve()
        }
    }

    @MainActor
    func markCompleted(fileSize: Int64) {
        let downloadBytes = metrics.completedBytes
        let knownTotal = max(downloadBytes, metrics.totalBytes)
        let finalTotal = knownTotal > 0 ? knownTotal : max(fileSize, 1)
        let lastSpeed = emaSpeed
        if finalTotal > (speedSamples.last?.bytes ?? 0) {
            speedSamples.append(SpeedSample(
                time: Date().timeIntervalSince1970,
                bytes: finalTotal,
                speed: max(0, lastSpeed),
                elapsed: activeSeconds
            ))
        }
        emaSpeed = 0
        speed = ""
        var next = DownloadMetrics(
            completedBytes: finalTotal,
            totalBytes: finalTotal,
            peakSpeed: peakSpeed,
            elapsed: activeSeconds
        )
        next.averageSpeed = averageSpeed(for: next, fallback: lastSpeed)
        if next != metrics { metrics = next }
    }

    private func averageSpeed(for metrics: DownloadMetrics, fallback: Double? = nil) -> Double {
        guard activeSeconds > 0.5 else { return fallback ?? emaSpeed }
        let delta = metrics.completedBytes - sessionStartBytes
        guard delta > 0 else { return 0 }
        return Double(delta) / activeSeconds
    }

    private func remainingTime(for metrics: DownloadMetrics) -> TimeInterval {
        let remaining = Double(max(0, metrics.totalBytes - metrics.completedBytes))
        guard remaining > 0 else { return 0 }
        let base = metrics.averageSpeed > 0 ? metrics.averageSpeed : emaSpeed
        guard base > 1 else { return 0 }
        return remaining / base
    }

    private func persistCurve(force: Bool = false) {
        guard let curveIdentifier, !speedSamples.isEmpty else { return }
        samplesSincePersist += 1
        guard force || samplesSincePersist >= 100 else { return }
        samplesSincePersist = 0
        let snapshot = speedSamples
        Task.detached(priority: .utility) {
            await SpeedCurveStore.shared.save(id: curveIdentifier, samples: snapshot)
        }
    }
}

enum DownloadStatus: String, Codable {
    case waiting
    case downloading
    case paused
    case completed
    case failed
    case cancelled

    var isTerminal: Bool {
        self == .completed || self == .cancelled
    }

    var isRunning: Bool {
        self == .downloading || self == .waiting
    }

    func acceptsTransition(to next: DownloadStatus) -> Bool {
        if self == next {
            return false
        }
        switch self {
        case .waiting:
            return next == .downloading || next == .paused || next == .failed || next == .cancelled
        case .downloading:
            return next == .waiting || next == .paused || next == .completed || next == .failed || next == .cancelled
        case .paused:
            return next == .waiting || next == .downloading || next == .completed || next == .failed || next == .cancelled
        case .failed:
            return next == .waiting || next == .downloading || next == .paused || next == .cancelled
        case .completed:
            return next == .downloading || next == .cancelled
        case .cancelled:
            return next == .waiting || next == .downloading || next == .paused
        }
    }
}

class DownloadRequest: Identifiable, ObservableObject, Equatable, @unchecked Sendable {
    let id: UUID
    let bundleIdentifier: String
    let version: String
    let name: String
    var createdAt: Date
    let package: DownloadArchive
    var versionId: String?
    @Published var localFilePath: String?
    @Published var maxConnections: Int

    private var cancellables: Set<AnyCancellable> = []
    @Published var runtime: DownloadRuntime { didSet { bindRuntime() } }

    var iconURL: String? {
        return package.iconURL
    }

    var isTestFlight: Bool {
        package.isTestFlight
            || localFilePath?.contains("/TestFlight/") == true
            || localFilePath?.hasPrefix("TestFlight/") == true
    }

    var identifier: Int {
        return package.identifier
    }

    init(id: UUID = UUID(), bundleIdentifier: String, version: String, name: String, package: DownloadArchive,
         versionId: String? = nil, maxConnections: Int? = nil) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.name = name
        self.createdAt = Date()
        self.package = package
        self.versionId = versionId
        self.maxConnections = DownloadConnectionSettings.clamp(maxConnections ?? DownloadConnectionSettings.defaultValue)
        self.runtime = DownloadRuntime()
        self.runtime.curveIdentifier = id.uuidString
        let curveID = id.uuidString
        let runtime = self.runtime
        Task.detached(priority: .utility) {
            let stored = SpeedCurveStore.shared.load(id: curveID)
            await MainActor.run {
                runtime.applyStoredSamples(stored)
            }
        }

        bindRuntime()
    }

    private func bindRuntime() {
        cancellables.removeAll()
        runtime.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    var hint: String {
        if let error = runtime.error {
            return error
        }
        return switch runtime.status {
        case DownloadStatus.waiting:
            "download_waiting".localized
        case DownloadStatus.downloading:
            [
                String(Int(runtime.progressValue * 100)) + "%",
                runtime.speed.isEmpty ? "" : runtime.speed,
            ]
            .compactMap { $0 }
            .joined(separator: " ")
        case DownloadStatus.paused:
            "download_paused".localized
        case DownloadStatus.completed:
            "download_completed".localized
        case DownloadStatus.failed:
            "download_failed".localized
        case DownloadStatus.cancelled:
            "status_cancelled".localized
        }
    }

    static func == (lhs: DownloadRequest, rhs: DownloadRequest) -> Bool {
        return lhs.id == rhs.id
    }
}

extension UnifiedDownloadManager {
    nonisolated private static let persistenceQueue = DispatchQueue(label: "download.persistence", qos: .utility)
    nonisolated(unsafe) private static var lastPersistedSequence = 0

    nonisolated(unsafe) private static var protectedDataRetryInstalled = false

    private func installProtectedDataRetry() {
        guard !Self.protectedDataRetryInstalled else { return }
        Self.protectedDataRetryInstalled = true
        NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard DownloadStore.shared.reopenIfNeeded() else { return }
                self.restoreDownloadTasks()
            }
        }
    }

    func saveDownloadTasks(synchronously: Bool = false) {
        guard hasRestoredTasks else { return }
        persistSequence += 1
        let sequence = persistSequence

        let saveData = DownloadTasksSaveData(
            downloadRequests: downloadRequests.map { request in
                DownloadRequestSaveData(
                    id: request.id,
                    bundleIdentifier: request.bundleIdentifier,
                    version: request.version,
                    name: request.name,
                    package: request.package,
                    versionId: request.versionId,
                    runtime: DownloadRuntimeSaveData(
                        status: request.runtime.status,
                        progressValue: request.runtime.progressValue,
                        error: request.runtime.error,
                        speed: request.runtime.speed,
                        localFilePath: request.localFilePath.map { relativePath(for: $0) },
                        completedBytes: request.runtime.completedBytes,
                        totalBytes: request.runtime.totalBytes
                    ),
                    createdAt: request.createdAt,
                    maxConnections: request.maxConnections
                )
            },
            completedRequests: Array(completedRequests),
            activeDownloads: Array(activeDownloads),
            waitingDownloads: Array(waitingDownloads),
            queueOrder: downloadQueue.map { $0.id }
        )

        // `.sync` from the main thread on termination: the process exits right after
        // willTerminate, so the write cannot be left to a utility-QoS queue. It also
        // serialises with any in-flight async save, so the newest snapshot wins.
        if synchronously {
            Self.persistenceQueue.sync {
                Self.persist(saveData, sequence: sequence)
            }
            return
        }
        Self.persistenceQueue.async {
            Self.persist(saveData, sequence: sequence)
        }
    }

    nonisolated private static func persist(_ saveData: DownloadTasksSaveData, sequence: Int) {
        guard sequence > lastPersistedSequence else { return }
        lastPersistedSequence = sequence
        if DownloadStore.shared.isAvailable {
            DownloadStore.shared.save(saveData)
        } else {
            saveLegacy(saveData)
        }
    }

    nonisolated private static func saveLegacy(_ saveData: DownloadTasksSaveData) {
        guard let data = try? JSONEncoder().encode(saveData) else { return }
        let url = tasksFileURL
        let manager = FileManager.default
        if manager.fileExists(atPath: url.path) {
            let backup = url.appendingPathExtension("bak")
            try? manager.removeItem(at: backup)
            try? manager.copyItem(at: url, to: backup)
        }
        try? data.write(to: url, options: .atomic)
        UserDefaults.standard.set(data, forKey: "DownloadTasks")
    }

    nonisolated static var tasksFileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DownloadTasks.json")
    }

    nonisolated private static let legacyBackupsImportedKey = "DownloadTasksLegacyBackupsImported"

    nonisolated private static var legacyBackupsAlreadyImported: Bool {
        UserDefaults.standard.bool(forKey: legacyBackupsImportedKey)
            || FileManager.default.fileExists(atPath: tasksFileURL.appendingPathExtension("migrated").path)
    }

    nonisolated private static func markLegacyBackupsImported() {
        UserDefaults.standard.set(true, forKey: legacyBackupsImportedKey)
        discardLegacyBackupsIfTakenOver()
    }

    nonisolated private static func discardLegacyBackupsIfTakenOver() {
        guard DownloadStore.shared.isAvailable else { return }
        try? FileManager.default.removeItem(at: tasksFileURL.appendingPathExtension("bak"))
        UserDefaults.standard.removeObject(forKey: "DownloadTasks")
    }

    static func loadPersistedTasksData() -> Data? {
        let store = DownloadStore.shared
        if let stored = store.load(),
        let data = try? JSONEncoder().encode(stored) {
            discardLegacyBackupsIfTakenOver()
            return data
        }

        let url = tasksFileURL
        if let data = try? Data(contentsOf: url),
        let decoded = try? JSONDecoder().decode(DownloadTasksSaveData.self, from: data) {
            store.save(decoded)
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("migrated"))
            markLegacyBackupsImported()
            return data
        }

        if DownloadStore.shared.isAvailable && legacyBackupsAlreadyImported { return nil }

        let backup = url.appendingPathExtension("bak")
        if let data = try? Data(contentsOf: backup),
        let decoded = try? JSONDecoder().decode(DownloadTasksSaveData.self, from: data) {
            DownloadStore.shared.save(decoded)
            markLegacyBackupsImported()
            return data
        }

        if let data = UserDefaults.standard.data(forKey: "DownloadTasks"),
        let decoded = try? JSONDecoder().decode(DownloadTasksSaveData.self, from: data) {
            DownloadStore.shared.save(decoded)
            markLegacyBackupsImported()
            return data
        }

        return nil
    }

    func restoreDownloadTasks() {
        guard DownloadStore.shared.isAvailable else {
            hasRestoredTasks = false
            installProtectedDataRetry()
            return
        }
        guard let data = Self.loadPersistedTasksData(),
              let saveData = try? JSONDecoder().decode(DownloadTasksSaveData.self, from: data) else {
            hasRestoredTasks = true
            return
        }
        let documentsPath = documentsDirectory.path
        let downloadsPath = downloadsDirectory.path
        let descriptors: [(id: UUID, bundleId: String, version: String, relativePath: String?)] = saveData.downloadRequests.map {
            ($0.id, $0.bundleIdentifier, $0.version, $0.runtime.localFilePath)
        }

        DispatchQueue.global(qos: .utility).async {
            let resolved = Self.resolveLocalFiles(for: descriptors, documentsPath: documentsPath, downloadsPath: downloadsPath)
            Task { @MainActor in
                self.finishRestore(saveData: saveData, resolvedPaths: resolved)
            }
        }
    }

    private nonisolated static func buildIPAIndex(
        in directories: [URL],
        scanLimitPerDirectory: Int = 5000
    ) -> [String: [String]] {
        var byName: [String: [String]] = [:]
        let fileManager = FileManager.default
        for dir in directories {
            guard let enumerator = fileManager.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            var scanned = 0
            for case let url as URL in enumerator {
                scanned += 1
                if scanned > scanLimitPerDirectory { break }
                guard url.pathExtension.lowercased() == "ipa" else { continue }
                byName[url.lastPathComponent, default: []].append(url.path)
            }
        }
        return byName
    }

    private nonisolated static func resolveLocalFiles(
        for descriptors: [(id: UUID, bundleId: String, version: String, relativePath: String?)],
        documentsPath: String,
        downloadsPath: String
    ) -> [UUID: String?] {
        var result: [UUID: String?] = [:]
        let fileManager = FileManager.default
        let libraryDir = NSSearchPathForDirectoriesInDomains(.libraryDirectory, .userDomainMask, true).first
        let cachesDir = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first
        let appSupportDir = NSSearchPathForDirectoriesInDomains(.applicationSupportDirectory, .userDomainMask, true).first

        let searchDirectories: [URL] = [
            URL(fileURLWithPath: downloadsPath),
            URL(fileURLWithPath: documentsPath),
            libraryDir.map { URL(fileURLWithPath: $0) },
            cachesDir.map { URL(fileURLWithPath: $0) },
            appSupportDir.map { URL(fileURLWithPath: $0).appendingPathComponent("Downloads") },
            appSupportDir.map { URL(fileURLWithPath: $0) }
        ].compactMap { $0 }

        var cachedIndex: [String: [String]]?
        var needsFallback = false
        for desc in descriptors {
            guard let relativePath = desc.relativePath else { continue }
            let fullPath = (documentsPath as NSString).appendingPathComponent(relativePath)
            if fileManager.fileExists(atPath: fullPath) { continue }
            let fileName = (relativePath as NSString).lastPathComponent
            let standardFileName = "\(desc.bundleId)_\(desc.version).ipa"
            var foundDirectly = false
            for dir in searchDirectories {
                if fileManager.fileExists(atPath: dir.appendingPathComponent(fileName).path)
                    || fileManager.fileExists(atPath: dir.appendingPathComponent(standardFileName).path) {
                    foundDirectly = true
                    break
                }
            }
            if !foundDirectly {
                needsFallback = true
                break
            }
        }
        if needsFallback {
            cachedIndex = buildIPAIndex(in: searchDirectories)
        }

        for desc in descriptors {
            guard let relativePath = desc.relativePath else {
                result[desc.id] = nil
                continue
            }

            let fullPath = (documentsPath as NSString).appendingPathComponent(relativePath)
            var resolvedPath: String? = nil

            if fileManager.fileExists(atPath: fullPath) {
                resolvedPath = fullPath
            } else {
                let fileName = (relativePath as NSString).lastPathComponent
                let standardFileName = "\(desc.bundleId)_\(desc.version).ipa"
                let searchFileNames = [fileName, standardFileName]

                for dir in searchDirectories {
                    for fname in searchFileNames {
                        let candidate = dir.appendingPathComponent(fname).path
                        if fileManager.fileExists(atPath: candidate) {
                            resolvedPath = candidate
                            break
                        }
                    }
                    if resolvedPath != nil { break }
                }

                if resolvedPath == nil, let index = cachedIndex {
                    for fname in searchFileNames {
                        if let path = index[fname]?.first {
                            resolvedPath = path
                            break
                        }
                    }
                    if resolvedPath == nil {
                        for (name, paths) in index {
                            if name.contains(desc.bundleId) && name.contains(desc.version), let path = paths.first {
                                resolvedPath = path
                                break
                            }
                        }
                    }
                }
            }

            result[desc.id] = resolvedPath
        }

        return result
    }

    private static func restoreKey(bundleIdentifier: String, name: String, version: String, isTestFlight: Bool) -> String {
        bundleIdentifier.isEmpty ? "\(name)|\(version)|\(isTestFlight)" : "\(bundleIdentifier)|\(version)|\(isTestFlight)"
    }

    private func finishRestore(saveData: DownloadTasksSaveData, resolvedPaths: [UUID: String?]) {
        var restoredRequests: [DownloadRequest] = []
        var seenKeys = Set<String>()

        for request in downloadRequests {
            seenKeys.insert(Self.restoreKey(
                bundleIdentifier: request.bundleIdentifier,
                name: request.name,
                version: request.version,
                isTestFlight: request.package.isTestFlight
            ))
        }

        for saveRequest in saveData.downloadRequests {
            let key = Self.restoreKey(
                bundleIdentifier: saveRequest.bundleIdentifier,
                name: saveRequest.name,
                version: saveRequest.version,
                isTestFlight: saveRequest.package.isTestFlight
            )
            if seenKeys.contains(key) {
                continue
            }
            seenKeys.insert(key)

            let request = DownloadRequest(
                id: saveRequest.id,
                bundleIdentifier: saveRequest.bundleIdentifier,
                version: saveRequest.version,
                name: saveRequest.name,
                package: saveRequest.package,
                versionId: saveRequest.versionId,
                maxConnections: saveRequest.maxConnections
            )

            request.runtime.status = saveRequest.runtime.status
            request.runtime.error = saveRequest.runtime.error
            request.runtime.restoreMetrics(
                completed: saveRequest.runtime.completedBytes ?? 0,
                total: saveRequest.runtime.totalBytes ?? 0,
                speedText: saveRequest.runtime.speed
            )
            request.createdAt = saveRequest.createdAt

            if let resolved = resolvedPaths[saveRequest.id], let path = resolved {
                request.localFilePath = path
            } else {
                request.localFilePath = nil
                if request.runtime.status == .completed {
                    request.runtime.transition(to: .cancelled)
                    request.runtime.error = "dl_err_local_file_missing".localized
                }
            }

            if request.runtime.status == .completed, request.runtime.totalBytes == 0,
               let path = request.localFilePath {
                let attributes = try? FileManager.default.attributesOfItem(atPath: path)
                if let size = (attributes?[.size] as? NSNumber)?.int64Value, size > 0 {
                    request.runtime.restoreMetrics(completed: size, total: size, speedText: "")
                }
            }

            restoredRequests.append(request)
        }

        let preexisting = downloadRequests.filter { request in
            !restoredRequests.contains(where: { $0.id == request.id })
        }
        downloadRequests = preexisting + restoredRequests

        completedRequests = Set(saveData.completedRequests)
        let savedActive = Set(saveData.activeDownloads)
        let savedWaiting = Set(saveData.waitingDownloads ?? [])
        let restoredIDs = Set(restoredRequests.map(\.id))

        for request in downloadRequests {
            if completedRequests.contains(request.id) {
                if request.localFilePath != nil {
                    request.runtime.transition(to: .completed)
                } else {
                    completedRequests.remove(request.id)
                    request.runtime.transition(to: .cancelled)
                    request.runtime.error = "dl_err_local_file_missing".localized
                }
            } else if savedActive.contains(request.id) || savedWaiting.contains(request.id)
                        || (restoredIDs.contains(request.id)
                            && (request.runtime.status == .downloading || request.runtime.status == .waiting)) {
                request.runtime.transition(to: .paused)
                request.runtime.activeConnections = 0
                request.runtime.pauseTransfer()
            }
        }

        hasRestoredTasks = true
        syncDownloadStatus()
        saveDownloadTasks()
    }

    func syncDownloadStatus() {
        Task { @MainActor in
            let activeIds = await downloadManager.activeDownloadIds

            for request in downloadRequests {
                let hasActiveTask = activeIds.contains(request.id.uuidString)

                if request.runtime.status == .downloading, !request.runtime.isSessionStarted {
                    request.runtime.beginTask(resumeBytes: request.runtime.completedBytes)
                }

                if request.runtime.status == .downloading && !hasActiveTask && !activeDownloads.contains(request.id) {
                    request.runtime.transition(to: .paused)
                    request.runtime.activeConnections = 0
                    request.runtime.pauseTransfer()
                    activeDownloads.remove(request.id)
                } else if request.runtime.status == .paused && hasActiveTask {
                    request.runtime.transition(to: .downloading)
                    activeDownloads.insert(request.id)
                }
            }
            processNextInQueue()

            let validActive = activeDownloads.filter { id in
                downloadRequests.contains(where: { $0.id == id })
            }
            activeDownloads = validActive

            for request in downloadRequests where IslandActivityManager.shared.hasActivity(key: islandKey(for: request)) {
                reportIslandProgress(request)
            }

            syncBackgroundKeepAlive()
        }
    }

    func pauseAllDownloads() {
        for request in downloadRequests {
            if request.runtime.status == DownloadStatus.downloading {
                if request.package.isTestFlight {
                    TestFlightDownloadManager.shared.pauseUnifiedDownload(taskID: request.id)
                } else {
                    downloadManager.pauseDownload(downloadId: request.id.uuidString)
                }
                request.runtime.transition(to: DownloadStatus.paused)
                request.runtime.activeConnections = 0
                request.runtime.pauseTransfer()
                activeDownloads.remove(request.id)
                reportIslandProgress(request)
            }
            if request.runtime.status == DownloadStatus.waiting {
                request.runtime.transition(to: DownloadStatus.paused)
                request.runtime.activeConnections = 0
                waitingDownloads.remove(request.id)
                reportIslandProgress(request)
            }
        }

        downloadQueue.removeAll()

        saveDownloadTasks()
        syncBackgroundKeepAlive()
    }

    func resumeAllDownloads() {
        let pausedRequests = downloadRequests.filter {
            $0.runtime.status == DownloadStatus.paused
        }

        for request in pausedRequests {
            if request.package.isTestFlight {
                request.runtime.transition(to: .downloading)
                request.runtime.resumeTransfer()
                activeDownloads.insert(request.id)
                reportIslandProgress(request)
                syncBackgroundKeepAlive()
                TestFlightDownloadManager.shared.resumeUnifiedDownload(
                    taskID: request.id,
                    bundle: request.package.bundleIdentifier
                )
            } else {
                startDownload(for: request)
            }
        }

        saveDownloadTasks()
    }
}

struct DownloadTasksSaveData: Codable {
    let downloadRequests: [DownloadRequestSaveData]
    let completedRequests: [UUID]
    let activeDownloads: [UUID]
    let waitingDownloads: [UUID]?
    let queueOrder: [UUID]?
}

struct DownloadRequestSaveData: Codable {
    let id: UUID
    let bundleIdentifier: String
    let version: String
    let name: String
    let packageIdentifier: Int
    let packageIconURL: String?
    let packagePrice: Double?
    let packageCurrency: String?
    var packageIsTestFlight: Bool?
    let versionId: String?
    let runtime: DownloadRuntimeSaveData
    var createdAt: Date
    var maxConnections: Int?

    init(id: UUID, bundleIdentifier: String, version: String, name: String, package: DownloadArchive, versionId: String?, runtime: DownloadRuntimeSaveData, createdAt: Date, maxConnections: Int? = nil) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.name = name
        self.packageIdentifier = package.identifier
        self.packageIconURL = package.iconURL
        self.packagePrice = package.price
        self.packageCurrency = package.currency
        self.packageIsTestFlight = package.isTestFlight
        self.versionId = versionId
        self.runtime = runtime
        self.createdAt = createdAt
        self.maxConnections = maxConnections
    }

    var package: DownloadArchive {
        return DownloadArchive(
            bundleIdentifier: bundleIdentifier,
            name: name,
            version: version,
            identifier: packageIdentifier,
            iconURL: packageIconURL,
            price: packagePrice,
            currency: packageCurrency,
            isTestFlight: packageIsTestFlight ?? false
        )
    }
}

struct DownloadRuntimeSaveData: Codable {
    let status: DownloadStatus
    let progressValue: Double
    let error: String?
    let speed: String
    let localFilePath: String?
    var completedBytes: Int64?
    var totalBytes: Int64?
}
