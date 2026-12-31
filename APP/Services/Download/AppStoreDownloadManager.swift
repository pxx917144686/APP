import Foundation
import CryptoKit
import SwiftUI
import UIKit

extension AppStoreDownloadManager {
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
            if let completionHandler = appDelegate.backgroundSessionCompletionHandler {
                DispatchQueue.main.async {
                    completionHandler()
                    appDelegate.backgroundSessionCompletionHandler = nil
                }
            }
        }
    }
}

struct DownloadStoreItem: Codable {
    let url: String
    let md5: String
    let sinfs: [DownloadSinfInfo]
    let metadata: DownloadAppMetadata
}

struct DownloadAppMetadata: Codable {
    let bundleId: String
    let bundleDisplayName: String
    let bundleShortVersionString: String
    let softwareVersionExternalIdentifier: String
    let softwareVersionExternalIdentifiers: [Int]?
}

struct DownloadSinfInfo: Codable {
    let id: Int
    let sinf: String
}

@MainActor
class IPAProcessor: @unchecked Sendable {
    static let shared = IPAProcessor()

    private init() {}

    func processIPA(
        at ipaPath: URL,
        withSinfs sinfs: [Any],
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let startTime = Date()
                let processedIPA = try self.processIPAFast(at: ipaPath, withSinfs: sinfs)
                _ = Date().timeIntervalSince(startTime)
                DispatchQueue.main.async {
                    completion(.success(processedIPA))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    nonisolated private func processIPAFast(at ipaPath: URL, withSinfs sinfs: [Any]) throws -> URL {
        guard let reader = ZipReader(url: ipaPath) else {
            throw NSError(domain: "IPAProcessing", code: 10, userInfo: [NSLocalizedDescriptionKey: "dl_err_ipa_no_central_dir".localized])
        }

        let appFolderName = findAppFolderName(in: reader.entries)
        guard let appName = appFolderName else {
            throw NSError(domain: "IPAProcessing", code: 11, userInfo: [NSLocalizedDescriptionKey: "dl_err_ipa_no_app_folder".localized])
        }

        let sinfFiles = generateSinfFiles(sinfs: sinfs)
        let metadataPlist = generateiTunesMetadataPlist(
            appName: appName,
            reader: reader
        )

        var filesToAdd: [(path: String, data: Data)] = []

        for (index, sinfData) in sinfFiles.enumerated() {
            let sinfPath = "Payload/\(appName).app/SC_Info/\(appName).sinf"
            if index == 0 {
                filesToAdd.append((sinfPath, sinfData))
            } else {
                let altPath = "Payload/\(appName).app/SC_Info/\(appName)_\(index).sinf"
                filesToAdd.append((altPath, sinfData))
            }
        }

        filesToAdd.append(("iTunesMetadata.plist", metadataPlist))

        let success = ZipWriter.add(filesToAdd, to: ipaPath)

        guard success else {
            throw NSError(domain: "IPAProcessing", code: 12, userInfo: [NSLocalizedDescriptionKey: "dl_err_incremental_add".localized])
        }

        return ipaPath
    }

    nonisolated private func findAppFolderName(in entries: [ZipEntry]) -> String? {
        for entry in entries {
            let path = entry.filename
            if path.hasPrefix("Payload/") && path.hasSuffix(".app/") {
                let name = path
                    .replacingOccurrences(of: "Payload/", with: "")
                    .replacingOccurrences(of: ".app/", with: "")
                return name
            }
        }
        for entry in entries {
            let path = entry.filename
            if path.hasPrefix("Payload/") && path.contains(".app/") {
                if let range = path.range(of: "Payload/"),
                   let endRange = path.range(of: ".app/") {
                    let name = String(path[range.upperBound..<endRange.lowerBound])
                    return name
                }
            }
        }
        return nil
    }

    nonisolated private func generateSinfFiles(sinfs: [Any]) -> [Data] {
        return sinfs.compactMap { sinf -> Data? in
            if let sinfInfo = sinf as? DownloadSinfInfo {
                return Data(base64Encoded: sinfInfo.sinf)
            }
            if let sinfDict = sinf as? [String: Any],
               let sinfString = sinfDict["sinf"] as? String {
                return Data(base64Encoded: sinfString)
            }
            return nil
        }
    }

    nonisolated private func generateiTunesMetadataPlist(
        appName: String,
        reader: ZipReader
    ) -> Data {
        var bundleId = "com.unknown.app"
        var displayName = appName
        var version = "1.0"

        let infoPlistPath = "Payload/\(appName).app/Info.plist"

        if let entry = reader.entry(named: infoPlistPath),
           let plistData = reader.data(for: entry),
           let plist = try? PropertyListSerialization.propertyList(
               from: plistData,
               options: [],
               format: nil
           ) as? [String: Any] {
            bundleId = plist["CFBundleIdentifier"] as? String ?? bundleId
            displayName = plist["CFBundleDisplayName"] as? String ??
                         plist["CFBundleName"] as? String ?? displayName
            version = plist["CFBundleVersion"] as? String ?? version
        }

        let metadataDict: [String: Any] = [
            "appleId": bundleId,
            "artistId": 0,
            "artistName": "Unknown Developer",
            "bundleId": bundleId,
            "bundleVersion": version,
            "copyright": "Copyright",
            "drmVersionNumber": 0,
            "fileExtension": "ipa",
            "fileName": "\(appName).app",
            "genre": "Productivity",
            "genreId": 6007,
            "itemId": 0,
            "itemName": displayName,
            "kind": "software",
            "playlistName": "iOS Apps",
            "price": 0.0,
            "priceDisplay": "Free",
            "rating": "4+",
            "releaseDate": "2025-01-01T00:00:00Z",
            "s": 143441,
            "softwareIcon57x57URL": "",
            "softwareIconNeedsShine": false,
            "softwareSupportedDeviceIds": [1, 2],
            "softwareVersionBundleId": bundleId,
            "softwareVersionExternalIdentifier": 0,
            "softwareVersionExternalIdentifiers": [],
            "subgenres": [],
            "vendorId": 0,
            "versionRestrictions": 0
        ]

        if let plistData = try? PropertyListSerialization.data(
            fromPropertyList: metadataDict,
            format: .xml,
            options: 0
        ) {
            return plistData
        }

        return Data()
    }
}

class AppStoreDownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = AppStoreDownloadManager()
    static let useSelfWrittenDownload = true
    private var sessions: [String: DownloadSession] = [:]
    private lazy var delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.app.download.delegate"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.background(
            withIdentifier: "com.app.appstoredownload.session"
        )
        config.connectionProxyDictionary = [
            "HTTPEnable": 0,
            "HTTPSEnable": 0,
            "SOCKSEnable": 0,
            "HTTPProxy": "",
            "HTTPSProxy": "",
            "SOCKSProxy": ""
        ]
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.shouldUseExtendedBackgroundIdleMode = true
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 7200
        config.allowsCellularAccess = true
        config.waitsForConnectivity = true
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.tlsMaximumSupportedProtocolVersion = .TLSv13
        config.networkServiceType = .default
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()
    private lazy var foregroundSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.connectionProxyDictionary = [
            "HTTPEnable": 0,
            "HTTPSEnable": 0,
            "SOCKSEnable": 0,
            "HTTPProxy": "",
            "HTTPSProxy": "",
            "SOCKSProxy": ""
        ]
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 7200
        config.allowsCellularAccess = true

        config.waitsForConnectivity = false
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.tlsMaximumSupportedProtocolVersion = .TLSv13
        config.networkServiceType = .default
        return URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
    }()

    private var persistedContexts: [String: DownloadContext] = [:]
    private var lastContextPersistAt: [String: Date] = [:]
    private let stateLock = NSLock()
    private var resourceBags: [String: CompositeDisposable] = [:]

    private func sessionState(_ downloadId: String) -> DownloadSession {
        if let existing = sessions[downloadId] {
            return existing
        }
        let created = DownloadSession(downloadId: downloadId)
        sessions[downloadId] = created
        return created
    }

    private func foregroundTransfer(_ downloadId: String) -> ForegroundTransfer {
        let holder = sessionState(downloadId)
        if holder.foreground == nil {
            holder.foreground = ForegroundTransfer(downloadId: downloadId)
        }
        return holder.foreground!
    }

    private func takeForegroundResponseError(_ downloadId: String) -> NSError? {
        let error = sessions[downloadId]?.foreground?.responseError
        sessions[downloadId]?.foreground?.responseError = nil
        return error
    }

    private func resourceBag(_ downloadId: String) -> CompositeDisposable {
        if let bag = resourceBags[downloadId] {
            return bag
        }
        let bag = CompositeDisposable()
        resourceBags[downloadId] = bag
        return bag
    }

    private func locked<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }

    private func progressPipeline(for downloadId: String) -> DownloadProgressPipeline {
        if let pipeline = sessions[downloadId]?.pipeline, !pipeline.isFinished {
            return pipeline
        }
        let pipeline = DownloadProgressPipeline(downloadId: downloadId) { [weak self] progress in
            self?.deliverProgress(progress)
        }
        sessionState(downloadId).pipeline = pipeline
        return pipeline
    }

    private func deliverProgress(_ progress: DownloadProgress) {
        let handler: (@Sendable (DownloadProgress) -> Void)? = locked {
            return sessions[progress.downloadId]?.progressHandler
        }
        guard let handler else { return }
        // Runs on the pipeline task thread; persistedContexts/lastContextPersistAt are
        // also mutated under stateLock from cleanup paths, so this must hold the lock.
        let shouldPersist = locked {
            guard persistedContexts[progress.downloadId] != nil else { return false }
            let now = Date()
            if let last = lastContextPersistAt[progress.downloadId], now.timeIntervalSince(last) < 2 {
                return false
            }
            lastContextPersistAt[progress.downloadId] = now
            return true
        }
        if shouldPersist {
            persistContext(
                for: progress.downloadId,
                bytesDownloaded: progress.bytesDownloaded,
                totalBytes: progress.totalBytes
            )
        }
        DispatchQueue.main.async {
            handler(progress)
        }
    }

    private struct WriteCapture: Sendable {
        let pipeline: DownloadProgressPipeline
        let bytes: Int64
        let totalBytes: Int64
        let isFinal: Bool
    }

    private struct CompleteCapture: Sendable {
        let id: String
        let destination: URL
        let storeItem: DownloadStoreItem
    }

    private struct DownloadContext: Codable {
        let downloadId: String
        let destinationPath: String
        let storeItem: DownloadStoreItem
        let bytesDownloaded: Int64
        let totalBytes: Int64
        let resumeDataPath: String?
    }

    private override init() {
        super.init()
        loadPersistedContexts()
        migrateResumeDataIfNeeded()
    }

    private func migrateResumeDataIfNeeded() {
        let key = "ResumeDataSchemaVersion"
        let current = 2
        if UserDefaults.standard.integer(forKey: key) >= current { return }

        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResumeData", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for file in files {
                try? FileManager.default.removeItem(at: file)
            }
        }
        for holder in sessions.values { holder.resumeData = nil }
        UserDefaults.standard.set(current, forKey: key)
    }

    private func loadPersistedContexts() {
        guard let data = UserDefaults.standard.data(forKey: "DownloadContexts") else { return }
        do {
            persistedContexts = try JSONDecoder().decode([String: DownloadContext].self, from: data)
        } catch {
        }
    }

    private func savePersistedContexts() {
        do {
            let data = try JSONEncoder().encode(persistedContexts)
            UserDefaults.standard.set(data, forKey: "DownloadContexts")
        } catch {
        }
    }

    private func persistContext(for downloadId: String, bytesDownloaded: Int64 = 0, totalBytes: Int64 = 0) {
        // Whole snapshot built under stateLock: sessions reads here race with the
        // delegate paths otherwise, and the dict write must serialise with removal.
        locked {
            guard let destination = sessions[downloadId]?.destination,
                  let storeItem = sessions[downloadId]?.storeItem else { return }

            var resumeDataPath: String? = nil
            if let resumeData = sessions[downloadId]?.resumeData {
                resumeDataPath = saveResumeData(resumeData, for: downloadId)
            }

            let context = DownloadContext(
                downloadId: downloadId,
                destinationPath: destination.path,
                storeItem: storeItem,
                bytesDownloaded: bytesDownloaded,
                totalBytes: totalBytes,
                resumeDataPath: resumeDataPath
            )
            persistedContexts[downloadId] = context
            savePersistedContexts()
        }
    }

    private func resumeDataPath(for downloadId: String) -> URL {
        let documentsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let resumeDir = documentsDir.appendingPathComponent("ResumeData", isDirectory: true)
        try? FileManager.default.createDirectory(at: resumeDir, withIntermediateDirectories: true)
        return resumeDir.appendingPathComponent("\(downloadId).resume")
    }

    private func saveResumeData(_ data: Data, for downloadId: String) -> String {
        let path = resumeDataPath(for: downloadId)
        do {
            try data.write(to: path)
            return path.path
        } catch {
            return path.path
        }
    }

    private func loadResumeData(for downloadId: String) -> Data? {
        let path = resumeDataPath(for: downloadId)
        guard let data = try? Data(contentsOf: path) else {
            return nil
        }
        return data
    }

    private func deleteResumeData(for downloadId: String) {
        let path = resumeDataPath(for: downloadId)
        try? FileManager.default.removeItem(at: path)
    }

    private func verifyDownloadedFile(downloadId: String, fileURL: URL, expectedMD5: String) -> Bool {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return false
        }

        return verifyFileIntegrity(fileURL: fileURL, expectedMD5: expectedMD5)
    }

    private func removePersistedContext(for downloadId: String) {
        persistedContexts.removeValue(forKey: downloadId)
        deleteResumeData(for: downloadId)
        savePersistedContexts()
    }

    func restoreBackgroundTasks(
        progressHandler: @escaping @Sendable (String, DownloadProgress) -> Void,
        completion: @escaping @Sendable (String, Result<DownloadResult, DownloadError>) -> Void
    ) {
        Task { @MainActor in
            let bgTasks = await urlSession.allTasks
            var restoredCount = 0

            for task in bgTasks {
                guard let downloadTask = task as? URLSessionDownloadTask,
                      let downloadId = downloadTask.taskDescription,
                      !downloadId.isEmpty else { continue }

                guard let context = locked({ persistedContexts[downloadId] }) else {
                    continue
                }

                locked {
                    sessionState(downloadId).backgroundTask = downloadTask
                    // A task the user paused in a previous launch comes back suspended; without
                    // this flag syncDownloadStatus() reports it as downloading again and
                    // resumeDownload() never calls resume() on it.
                    if downloadTask.state == .suspended {
                        sessionState(downloadId).isSuspended = true
                    }
                    sessionState(downloadId).destination = URL(fileURLWithPath: context.destinationPath)
                    sessionState(downloadId).storeItem = context.storeItem
                    sessionState(downloadId).startedAt = Date()

                    sessionState(downloadId).progressHandler = { progress in
                        progressHandler(downloadId, progress)
                    }
                    sessionState(downloadId).completionHandler = { result in
                        completion(downloadId, result)
                    }
                    _ = progressPipeline(for: downloadId)
                }

                restoredCount += 1
            }

            let fgTasks = await foregroundSession.allTasks
            for task in fgTasks {
                guard let dataTask = task as? URLSessionDataTask,
                      let downloadId = dataTask.taskDescription,
                      !downloadId.isEmpty else { continue }

                guard sessions[downloadId]?.foreground?.task == nil else {
                    continue
                }

                guard let context = locked({ persistedContexts[downloadId] }) else {
                    continue
                }

                locked {
                    foregroundTransfer(downloadId).task = dataTask
                    if dataTask.state == .suspended {
                        sessionState(downloadId).isSuspended = true
                    }
                    sessionState(downloadId).destination = URL(fileURLWithPath: context.destinationPath)
                    sessionState(downloadId).storeItem = context.storeItem
                    sessionState(downloadId).startedAt = Date()

                    sessionState(downloadId).progressHandler = { progress in
                        progressHandler(downloadId, progress)
                    }
                    sessionState(downloadId).completionHandler = { result in
                        completion(downloadId, result)
                    }
                    _ = progressPipeline(for: downloadId)
                }

                restoredCount += 1
            }

            if restoredCount > 0 {
                DiagnosticsLog.log("download restore tasks=\(restoredCount)")
            }
        }
    }

    @MainActor
    func downloadApp(
        appIdentifier: String,
        account: Account,
        destinationURL: URL,
        appVersion: String? = nil,
        downloadId: String? = nil,
        prefetchedSongList: [[String: Any]]? = nil,
        maxConnections: Int = DownloadConnectionSettings.defaultValue,
        progressHandler: @escaping @Sendable (DownloadProgress) -> Void,
        completion: @escaping @Sendable (Result<DownloadResult, DownloadError>) -> Void
    ) {
        let downloadId = downloadId ?? UUID().uuidString

        if hasActiveDownload(for: downloadId) || sessions[downloadId]?.isStarting == true {
            attachHandlers(for: downloadId, progressHandler: progressHandler, completion: completion)
            return
        }

        locked {
            sessions[downloadId]?.isCompleted = false
            sessions[downloadId]?.isRetrying = false
            sessionState(downloadId).isStarting = true
        }

        Task { @MainActor in
            defer {
                locked { sessions[downloadId]?.isStarting = false }
            }
            do {
                let dsPersonId = account.dsPersonId
                let passwordToken = account.passwordToken
                let storeFront = account.storeResponse.storeFront

                func fetchDownloadPlist(appVersion: String?) async throws -> [String: Any] {
                    try await StoreRequest.shared.downloadRawPlist(
                        appIdentifier: appIdentifier,
                        directoryServicesIdentifier: dsPersonId,
                        appVersion: appVersion,
                        passwordToken: passwordToken,
                        storeFront: storeFront
                    )
                }

                var plistResponse: [String: Any]
                if let prefetchedSongList, !prefetchedSongList.isEmpty {
                    plistResponse = ["songList": prefetchedSongList]
                } else {
                    plistResponse = try await fetchDownloadPlist(appVersion: appVersion)

                    if let failureType = plistResponse["failureType"] as? String,
                       !failureType.isEmpty, appVersion != nil,
                       StoreRequest.isDelistedFailure(failureType) {
                        plistResponse = try await fetchDownloadPlist(appVersion: nil)
                    }
                }
                var downloadStoreItem: DownloadStoreItem?
                if let songList = plistResponse["songList"] as? [[String: Any]], !songList.isEmpty {
                    let firstSongItem = songList[0]
                    downloadStoreItem = convertToDownloadStoreItem(from: firstSongItem)
                } else {
                    let failureType = plistResponse["failureType"] as? String ?? ""
                    let customerMessage = plistResponse["customerMessage"] as? String ?? ""
                    if !failureType.isEmpty {
                        let dm = self.mapStoreError(failureType, customerMessage: customerMessage.isEmpty ? nil : customerMessage)
                        DispatchQueue.main.async {
                            completion(.failure(dm))
                        }
                        return
                    }
                    let error: DownloadError = .licenseError("dl_err_not_purchased".localized)
                    DispatchQueue.main.async {
                        completion(.failure(error))
                    }
                    return
                }
                guard let storeItem = downloadStoreItem else {
                    let error: DownloadError = .unknownError("dl_err_create_item".localized)
                    DispatchQueue.main.async {
                        completion(.failure(error))
                    }
                    return
                }
                await startFileDownload(
                    downloadId: downloadId,
                    storeItem: storeItem,
                    destinationURL: destinationURL,
                    maxConnections: maxConnections,
                    progressHandler: progressHandler,
                    completion: completion
                )
            } catch StoreError.codeRequired {
                DispatchQueue.main.async {
                    completion(.failure(.authenticationError("dl_err_itunes_session_2fa".localized)))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(.networkError(error)))
                }
            }
        }
    }
    private func convertToDownloadStoreItem(from storeItem: Any) -> DownloadStoreItem {
        if let dict = storeItem as? [String: Any] {
            let url = dict["URL"] as? String ?? ""
            let md5 = dict["md5"] as? String ?? ""
            var bundleId = "unknown"
            var bundleDisplayName = "Unknown App"
            var bundleShortVersionString = "1.0"
            var softwareVersionExternalIdentifier = "0"
            var softwareVersionExternalIdentifiers: [Int] = []
            if let metadata = dict["metadata"] as? [String: Any] {
                bundleId = metadata["softwareVersionBundleId"] as? String ?? "unknown"
                bundleDisplayName = metadata["bundleDisplayName"] as? String ?? "Unknown App"
                bundleShortVersionString = metadata["bundleShortVersionString"] as? String ?? "1.0"
                if let extId = metadata["softwareVersionExternalIdentifier"] as? Int {
                    softwareVersionExternalIdentifier = String(extId)
                }
                softwareVersionExternalIdentifiers = metadata["softwareVersionExternalIdentifiers"] as? [Int] ?? []
            }
            var sinfs: [DownloadSinfInfo] = []
            if let sinfsArray = dict["sinfs"] as? [[String: Any]] {
                for (index, sinfDict) in sinfsArray.enumerated() {
                    let sinfId = sinfDict["id"] as? Int ?? index
                    if let sinfData = sinfDict["sinf"] {
                        var finalSinfData: String = ""
                        if let stringData = sinfData as? String {
                            finalSinfData = stringData
                        } else if let dataData = sinfData as? Data {
                            finalSinfData = dataData.base64EncodedString()
                        } else {
                            finalSinfData = "\(sinfData)"
                        }
                        if !finalSinfData.isEmpty && finalSinfData.count > 10 {
                            let sinfInfo = DownloadSinfInfo(
                                id: sinfId,
                                sinf: finalSinfData
                            )
                            sinfs.append(sinfInfo)
                        } else {
                        }
                    } else {
                    }
                }
            } else {
            }
            guard !url.isEmpty && !md5.isEmpty else {
                return createDefaultDownloadStoreItem()
            }
            let downloadMetadata = DownloadAppMetadata(
                bundleId: bundleId,
                bundleDisplayName: bundleDisplayName,
                bundleShortVersionString: bundleShortVersionString,
                softwareVersionExternalIdentifier: softwareVersionExternalIdentifier,
                softwareVersionExternalIdentifiers: softwareVersionExternalIdentifiers
            )
            return DownloadStoreItem(
                url: url,
                md5: md5,
                sinfs: sinfs,
                metadata: downloadMetadata
            )
        } else {
            return createDefaultDownloadStoreItem()
        }
    }
    private func createDefaultDownloadStoreItem() -> DownloadStoreItem {
        return DownloadStoreItem(
            url: "",
            md5: "",
            sinfs: [],
            metadata: DownloadAppMetadata(
                bundleId: "unknown",
                bundleDisplayName: "Unknown App",
                bundleShortVersionString: "1.0",
                softwareVersionExternalIdentifier: "0",
                softwareVersionExternalIdentifiers: []
            )
        )
    }
    @MainActor
    private func startFileDownload(
        downloadId: String,
        storeItem: DownloadStoreItem,
        destinationURL: URL,
        maxConnections: Int,
        progressHandler: @escaping @Sendable (DownloadProgress) -> Void,
        completion: @escaping @Sendable (Result<DownloadResult, DownloadError>) -> Void
    ) async {
        guard let downloadURL = URL(string: storeItem.url) else {
            DispatchQueue.main.async {
                completion(.failure(.unknownError("dl_err_invalid_url_detail".localized(storeItem.url))))
            }
            return
        }
        let useDirectDownload = Self.useSelfWrittenDownload
            || EnvironmentDetector.shared.isTrollStore
            || EnvironmentDetector.shared.isJailbroken
        if useDirectDownload {
            locked { sessionState(downloadId).sessionType = "direct" }
            await startDirectDownload(
                downloadId: downloadId,
                storeItem: storeItem,
                destinationURL: destinationURL,
                maxConnections: maxConnections,
                progressHandler: progressHandler,
                completion: completion
            )
            return
        }
        locked {
            sessionState(downloadId).sessionType = "background"
            let session = urlSession
            var request = URLRequest(url: downloadURL)
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            request.setValue("*/*", forHTTPHeaderField: "Accept")
            let downloadTask: URLSessionDownloadTask
            if let resumeData = sessions[downloadId]?.resumeData {
                downloadTask = session.downloadTask(withResumeData: resumeData)
                sessions[downloadId]?.resumeData = nil
            } else if let savedResumeData = loadResumeData(for: downloadId) {
                downloadTask = session.downloadTask(withResumeData: savedResumeData)
            } else {
                downloadTask = session.downloadTask(with: request)
            }
            downloadTask.taskDescription = downloadId
            sessionState(downloadId).startedAt = Date()
            sessionState(downloadId).backgroundTask = downloadTask
            sessionState(downloadId).progressHandler = progressHandler
            _ = progressPipeline(for: downloadId)
            sessionState(downloadId).destination = destinationURL
            sessionState(downloadId).storeItem = storeItem
            sessionState(downloadId).completionHandler = completion
            persistContext(for: downloadId)
            downloadTask.resume()
        }
    }
    @MainActor
    private func startDirectDownload(
        downloadId: String,
        storeItem: DownloadStoreItem,
        destinationURL: URL,
        maxConnections: Int,
        progressHandler: @escaping @Sendable (DownloadProgress) -> Void,
        completion: @escaping @Sendable (Result<DownloadResult, DownloadError>) -> Void
    ) async {
        guard let downloadURL = URL(string: storeItem.url) else {
            completion(.failure(.unknownError("dl_err_invalid_url".localized)))
            return
        }
        let shouldStart: Bool = locked {
            if sessions[downloadId]?.foreground?.task != nil || sessions[downloadId]?.isSegmented == true {
                sessionState(downloadId).progressHandler = progressHandler
                sessionState(downloadId).completionHandler = completion
                return false
            }
            sessionState(downloadId).destination = destinationURL
            sessionState(downloadId).storeItem = storeItem
            sessionState(downloadId).completionHandler = completion
            sessionState(downloadId).progressHandler = progressHandler
            sessionState(downloadId).startedAt = Date()
            sessionState(downloadId).isSegmented = true
            sessionState(downloadId).maxConnections = maxConnections
            sessionState(downloadId).authFallbackTried = false
            _ = progressPipeline(for: downloadId)
            return true
        }
        guard shouldStart else { return }
        let existingTasks = await foregroundSession.allTasks
        if let existingTask = existingTasks.first(where: { $0.taskDescription == downloadId }) as? URLSessionDataTask,
           existingTask.state == .running || existingTask.state == .suspended {
            locked {
                foregroundTransfer(downloadId).task = existingTask
            }
            return
        }
        let tempDir = NSTemporaryDirectory()
        let tempFileURL = URL(fileURLWithPath: tempDir).appendingPathComponent("\(downloadId).tmp")
        locked { foregroundTransfer(downloadId).tempFileURL = tempFileURL }
        if MisterDownloader.shared.start(
            downloadId: downloadId,
            url: downloadURL,
            destination: tempFileURL,
            connections: maxConnections,
            onProgress: { [weak self] bytesDownloaded, totalBytes, activeConnections in
                self?.handleSegmentedProgress(
                    downloadId: downloadId,
                    bytesDownloaded: bytesDownloaded,
                    totalBytes: totalBytes,
                    activeConnections: activeConnections
                )
            },
            onFinish: { [weak self] result in
                self?.handleSegmentedCompletion(downloadId: downloadId, result: result)
            }
        ) {
            locked { sessions[downloadId]?.sessionType = "mister" }
            return
        }
        await SegmentedIPADownloader.shared.start(
            downloadId: downloadId,
            url: downloadURL,
            tempFileURL: tempFileURL,
            maxConnections: maxConnections,
            onProgress: { [weak self] bytesDownloaded, totalBytes, activeConnections in
                self?.handleSegmentedProgress(
                    downloadId: downloadId,
                    bytesDownloaded: bytesDownloaded,
                    totalBytes: totalBytes,
                    activeConnections: activeConnections
                )
            },
            onFinish: { [weak self] result in
                self?.handleSegmentedCompletion(downloadId: downloadId, result: result)
            }
        )
    }
    private func handleSegmentedProgress(downloadId: String, bytesDownloaded: Int64, totalBytes: Int64, activeConnections: Int) {
        let pipeline: DownloadProgressPipeline? = locked {
            guard sessions[downloadId]?.progressHandler != nil,
                  sessions[downloadId]?.startedAt != nil else { return nil }
            return progressPipeline(for: downloadId)
        }
        pipeline?.send(
            bytes: bytesDownloaded,
            totalBytes: totalBytes,
            activeConnections: activeConnections
        )
    }
    private func handleSegmentedCompletion(downloadId: String, result: Result<(tempFileURL: URL, totalBytes: Int64), DownloadError>) {
        _ = locked { sessions[downloadId]?.isSegmented = false }
        switch result {
        case .success(let payload):
            DiagnosticsLog.log("download file ready \(downloadId) bytes=\(payload.totalBytes)")
            let pipeline: DownloadProgressPipeline = locked { progressPipeline(for: downloadId) }
            pipeline.send(
                bytes: payload.totalBytes,
                totalBytes: payload.totalBytes,
                activeConnections: 0
            )
            pipeline.complete()
            finalizeDownloadedFile(
                downloadId: downloadId,
                tempFileURL: payload.tempFileURL,
                downloadedFileSize: payload.totalBytes,
                expectedSize: payload.totalBytes
            )
        case .failure(let error):
            DiagnosticsLog.log("download failed \(downloadId): \(error.localizedDescription)")
            if shouldRetryWithCookieDownloader(downloadId: downloadId, error: error) {
                retryWithCookieDownloader(downloadId: downloadId)
                return
            }
            safeComplete(downloadId: downloadId, result: .failure(error))
        }
    }
    private func shouldRetryWithCookieDownloader(downloadId: String, error: DownloadError) -> Bool {
        locked {
            guard let session = sessions[downloadId], session.sessionType == "mister",
                  !session.authFallbackTried else { return false }
            guard error.isHTTPAuthFailure else { return false }
            session.authFallbackTried = true
            return true
        }
    }
    private func retryWithCookieDownloader(downloadId: String) {
        let payload: (url: URL, tempFileURL: URL, connections: Int)? = locked {
            guard let session = sessions[downloadId],
                  let storeItem = session.storeItem,
                  !storeItem.url.isEmpty, let url = URL(string: storeItem.url),
                  let tempFileURL = session.foreground?.tempFileURL else { return nil }
            session.isSegmented = true
            session.sessionType = "mister_cookie_retry"
            return (url, tempFileURL, session.maxConnections)
        }
        guard let payload else {
            safeComplete(downloadId: downloadId, result: .failure(.unknownError("dl_err_unknown_detail".localized("cookie retry missing context"))))
            return
        }
        NSLog("[DownloadManager] \(downloadId) mister auth failure, retrying with cookie-capable segmented downloader")
        DiagnosticsLog.log("download \(downloadId) fallback to cookie-capable segmented downloader")
        Task { [weak self] in
            await SegmentedIPADownloader.shared.start(
                downloadId: downloadId,
                url: payload.url,
                tempFileURL: payload.tempFileURL,
                maxConnections: payload.connections,
                onProgress: { [weak self] bytesDownloaded, totalBytes, activeConnections in
                    self?.handleSegmentedProgress(
                        downloadId: downloadId,
                        bytesDownloaded: bytesDownloaded,
                        totalBytes: totalBytes,
                        activeConnections: activeConnections
                    )
                },
                onFinish: { [weak self] result in
                    self?.handleSegmentedCompletion(downloadId: downloadId, result: result)
                }
            )
        }
    }
    @MainActor
    private func retryWithForegroundDownload(
        downloadId: String,
        storeItem: DownloadStoreItem,
        destinationURL: URL
    ) {
        let tempDir = NSTemporaryDirectory()
        let tempFileURL = URL(fileURLWithPath: tempDir).appendingPathComponent("\(downloadId).tmp")
        locked {
            sessionState(downloadId).destination = destinationURL
            sessionState(downloadId).storeItem = storeItem
            sessionState(downloadId).startedAt = Date()
            foregroundTransfer(downloadId).written = 0
            sessionState(downloadId).sessionType = "foreground_retry"
            foregroundTransfer(downloadId).tempFileURL = tempFileURL
            progressPipeline(for: downloadId).reset()
        }
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: tempFileURL.path) {
            try? fileManager.removeItem(at: tempFileURL)
        }
        fileManager.createFile(atPath: tempFileURL.path, contents: nil)
        if let fileHandle = try? FileHandle(forWritingTo: tempFileURL) {
            locked {
                foregroundTransfer(downloadId).fileHandle = fileHandle
                resourceBag(downloadId).add(fileHandle: fileHandle)
            }
        }
        guard let downloadURL = URL(string: storeItem.url) else {
            safeComplete(downloadId: downloadId, result: .failure(.unknownError("dl_err_invalid_url".localized)))
            return
        }
        var request = URLRequest(url: downloadURL)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let dataTask = foregroundSession.dataTask(with: request)
        dataTask.taskDescription = downloadId
        locked { foregroundTransfer(downloadId).task = dataTask }
        dataTask.resume()
    }
    private func verifyFileIntegrity(fileURL: URL, expectedMD5: String) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return false
        }
        defer { try? handle.close() }
        var hasher = Insecure.MD5()
        while true {
            guard let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty else {
                break
            }
            hasher.update(data: chunk)
        }
        let calculatedMD5 = hasher.finalize().map { String(format: "%02hhx", $0) }.joined()
        return calculatedMD5.lowercased() == expectedMD5.lowercased()
    }
    func pauseDownload(downloadId: String) {
        let tasks: [URLSessionTask] = locked {
            var tasks: [URLSessionTask] = []
            if let task = sessions[downloadId]?.backgroundTask { tasks.append(task) }
            if let task = sessions[downloadId]?.foreground?.task { tasks.append(task) }
            if !tasks.isEmpty {
                sessionState(downloadId).isSuspended = true
            }
            return tasks
        }
        tasks.forEach { $0.suspend() }
        if locked({ sessions[downloadId]?.isSegmented == true }) {
            if MisterDownloader.shared.isActive(downloadId: downloadId) {
                MisterDownloader.shared.cancel(downloadId: downloadId)
            } else {
                SegmentedIPADownloader.shared.pause(downloadId: downloadId)
            }
        }
    }
    func resumeDownload(downloadId: String) {
        let tasks: [URLSessionTask] = locked {
            sessions[downloadId]?.pipeline?.reset()
            var tasks: [URLSessionTask] = []
            if sessions[downloadId]?.isSuspended == true {
                sessions[downloadId]?.isSuspended = false
                if let task = sessions[downloadId]?.backgroundTask { tasks.append(task) }
                if let task = sessions[downloadId]?.foreground?.task { tasks.append(task) }
            }
            return tasks
        }
        tasks.forEach { $0.resume() }
        if locked({ sessions[downloadId]?.isSegmented == true }) {
            if SegmentedIPADownloader.shared.resume(downloadId: downloadId) {
                return
            }
            let fallback: (storeItem: DownloadStoreItem, destination: URL, progress: @Sendable (DownloadProgress) -> Void, completion: @Sendable (Result<DownloadResult, DownloadError>) -> Void)? = locked {
                guard let storeItem = sessions[downloadId]?.storeItem,
                      let destination = sessions[downloadId]?.destination,
                      let progress = sessions[downloadId]?.progressHandler,
                      let completion = sessions[downloadId]?.completionHandler else { return nil }
                sessions[downloadId]?.isSegmented = false
                sessions[downloadId]?.isSuspended = false
                return (storeItem, destination, progress, completion)
            }
            guard let fallback else { return }
            Task { @MainActor in
                await self.startDirectDownload(
                    downloadId: downloadId,
                    storeItem: fallback.storeItem,
                    destinationURL: fallback.destination,
                    maxConnections: DownloadConnectionSettings.defaultValue,
                    progressHandler: fallback.progress,
                    completion: fallback.completion
                )
            }
        }
    }
    func hasSuspendedTasks(for downloadId: String) -> Bool {
        let directSuspended = locked { sessions[downloadId]?.isSuspended == true }
        if directSuspended { return true }
        if locked({ sessions[downloadId]?.isSegmented == true }) {
            return SegmentedIPADownloader.shared.isPaused(downloadId: downloadId)
        }
        return false
    }
    func cancelDownload(downloadId: String) {
        let tasks: [URLSessionTask] = locked {
            var tasks: [URLSessionTask] = []
            if let task = sessions[downloadId]?.backgroundTask {
                tasks.append(task)
                sessions[downloadId]?.backgroundTask = nil
            }
            if let task = sessions[downloadId]?.foreground?.task {
                tasks.append(task)
                sessions[downloadId]?.foreground?.task = nil
            }
            return tasks
        }
        tasks.forEach { $0.cancel() }
        if locked({ sessions[downloadId]?.isSegmented == true }) {
            if MisterDownloader.shared.isActive(downloadId: downloadId) {
                MisterDownloader.shared.cancel(downloadId: downloadId)
            } else {
                SegmentedIPADownloader.shared.cancel(downloadId: downloadId)
            }
        }
        _ = locked { sessions[downloadId]?.isStarting = false }
    }
    func purgeDownloadArtifacts(downloadId: String) {
        _ = locked { sessions[downloadId]?.isSegmented = false }
        MisterDownloader.shared.discard(downloadId: downloadId)
        SegmentedIPADownloader.shared.discard(downloadId: downloadId)
        cleanupDownload(downloadId: downloadId)
    }
    var activeDownloadIds: Set<String> {
        get async {
            let tasks = await urlSession.allTasks
            let ids = tasks.compactMap { task -> String? in
                // allTasks still returns tasks the user paused; they are not making progress.
                guard task.state != .suspended else { return nil }
                guard let desc = task.taskDescription, !desc.isEmpty else { return nil }
                return desc
            }
            var result = Set(ids)
            let segmentedIds: Set<String> = locked {
                result.formUnion(sessions.compactMap { $0.value.backgroundTask != nil ? $0.key : nil })
                result.formUnion(sessions.compactMap { $0.value.foreground?.task != nil ? $0.key : nil })
                result.formUnion(sessions.compactMap { $0.value.isSegmented ? $0.key : nil })
                result.subtract(sessions.compactMap { $0.value.isSuspended ? $0.key : nil })
                return Set(sessions.compactMap { $0.value.isSegmented ? $0.key : nil })
            }
            let pausedSegmented = segmentedIds.filter { SegmentedIPADownloader.shared.isPaused(downloadId: $0) }
            result.subtract(pausedSegmented)
            return result
        }
    }
    func hasActiveDownload(for downloadId: String) -> Bool {
        locked {
            if sessions[downloadId]?.isStarting == true {
                return true
            }
            if sessions[downloadId]?.backgroundTask != nil {
                return true
            }
            if sessions[downloadId]?.foreground?.task != nil {
                return true
            }
            return sessions[downloadId]?.isSegmented == true
        }
    }
    func hasBackgroundTask(for downloadId: String) async -> Bool {
        let backgroundTasks = await urlSession.allTasks
        let hasBg = backgroundTasks.contains { task in
            task.taskDescription == downloadId
        }
        if hasBg {
            return true
        }
        let directTasks = await foregroundSession.allTasks
        let hasDirect = directTasks.contains { task in
            task.taskDescription == downloadId
        }
        return hasDirect
    }
    func attachHandlers(
        for downloadId: String,
        progressHandler: @escaping @Sendable (DownloadProgress) -> Void,
        completion: @escaping @Sendable (Result<DownloadResult, DownloadError>) -> Void
    ) {
        locked {
            sessionState(downloadId).progressHandler = progressHandler
            sessionState(downloadId).completionHandler = completion
        }
    }
    private func safeComplete(downloadId: String, result: Result<DownloadResult, DownloadError>) {
        let handler: (@Sendable (Result<DownloadResult, DownloadError>) -> Void)? = locked {
            guard sessions[downloadId]?.isCompleted != true else { return nil }
            sessionState(downloadId).isCompleted = true
            return sessions[downloadId]?.completionHandler
        }
        guard let handler else { return }
        DispatchQueue.main.async { [weak self] in
            handler(result)
            self?.cleanupDownload(downloadId: downloadId)
        }
    }
    private func cleanupDownload(downloadId: String) {
        let holder: DownloadSession? = locked {
            lastContextPersistAt.removeValue(forKey: downloadId)
            removePersistedContext(for: downloadId)
            return sessions.removeValue(forKey: downloadId)
        }
        let bag = locked { resourceBags.removeValue(forKey: downloadId) }
        bag?.dispose()
        holder?.dispose()
    }
    private func generateGUID() -> String {
        return UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).uppercased()
    }
    private func mapStoreError(_ failureType: String, customerMessage: String?) -> DownloadError {
        switch failureType {
        case "INVALID_ITEM":
            return .appNotFound(customerMessage ?? "dl_err_app_not_found_short".localized)
        case "INVALID_LICENSE":
            return .licenseError(customerMessage ?? "dl_err_license_invalid".localized)
        case "INVALID_CREDENTIALS":
            return .authenticationError(customerMessage ?? "dl_err_auth_failed".localized)
        default:
            return .unknownError(customerMessage ?? "dl_err_unknown".localized)
        }
    }
}
extension AppStoreDownloadManager {
    private func downloadId(for task: URLSessionTask) -> String? {
        if let taskDesc = task.taskDescription, !taskDesc.isEmpty {
            return taskDesc
        }
        return sessions.first(where: { $0.value.backgroundTask == task })?.key
    }
    private func expectedReceiveSize(_ task: URLSessionDownloadTask) -> Int64 {
        let expected = task.countOfBytesExpectedToReceive
        return expected > 0 ? expected : task.countOfBytesReceived
    }
    private func actualFileSize(at url: URL, fallback: Int64) -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value else {
            return fallback
        }
        return size
    }
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let downloadId: String = locked({ self.downloadId(for: downloadTask) }) else { return }
        let resolved: (destination: URL, storeItem: DownloadStoreItem)? = locked {
            if sessions[downloadId]?.destination == nil || sessions[downloadId]?.storeItem == nil,
               let context = persistedContexts[downloadId] {
                sessionState(downloadId).destination = URL(fileURLWithPath: context.destinationPath)
                sessionState(downloadId).storeItem = context.storeItem
            }
            guard let destinationURL = sessions[downloadId]?.destination,
                  let storeItem = sessions[downloadId]?.storeItem else { return nil }
            return (destinationURL, storeItem)
        }
        guard let destinationURL = resolved?.destination,
              let storeItem = resolved?.storeItem else {
            safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_local_file_missing".localized)))
            return
        }
        var actualLocation = location
        if !FileManager.default.fileExists(atPath: location.path) {
            let tempDownloadPath = destinationURL.path + ".download"
            if FileManager.default.fileExists(atPath: tempDownloadPath) {
                actualLocation = URL(fileURLWithPath: tempDownloadPath)
            } else if let foundURL = findDownloadedFile(
                downloadId: downloadId,
                location: location,
                destinationURL: destinationURL,
                expectedSize: expectedReceiveSize(downloadTask)
            ) {
                actualLocation = foundURL
            } else if let lastResortURL = lastResortFileSearch(
                expectedSize: expectedReceiveSize(downloadTask),
                downloadId: downloadId
            ) {
                actualLocation = lastResortURL
            }
        }
        guard FileManager.default.fileExists(atPath: actualLocation.path) else {
            Task { @MainActor in
                self.locked { self.sessionState(downloadId).isRetrying = true }
                self.retryWithForegroundDownload(
                    downloadId: downloadId,
                    storeItem: storeItem,
                    destinationURL: destinationURL
                )
            }
            return
        }
        do {
            let targetDirectory = destinationURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: targetDirectory.path) {
                try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true, attributes: nil)
            }
            if actualLocation.path != destinationURL.path {
                let tempTargetURL = destinationURL.appendingPathExtension("tmp")
                if FileManager.default.fileExists(atPath: tempTargetURL.path) {
                    try FileManager.default.removeItem(at: tempTargetURL)
                }
                try FileManager.default.moveItem(at: actualLocation, to: tempTargetURL)
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    do {
                        _ = try FileManager.default.replaceItemAt(
                            destinationURL,
                            withItemAt: tempTargetURL,
                            backupItemName: nil,
                            options: []
                        )
                    } catch {
                        try? FileManager.default.removeItem(at: destinationURL)
                        try FileManager.default.moveItem(at: tempTargetURL, to: destinationURL)
                    }
                } else {
                    try FileManager.default.moveItem(at: tempTargetURL, to: destinationURL)
                }
            }
            if !storeItem.md5.isEmpty {
                let isValid = verifyDownloadedFile(
                    downloadId: downloadId,
                    fileURL: destinationURL,
                    expectedMD5: storeItem.md5
                )
                if !isValid {
                    safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_md5_mismatch".localized)))
                    return
                }
            }
            let result = DownloadResult(
                downloadId: downloadId,
                fileURL: destinationURL,
                fileSize: actualFileSize(at: destinationURL, fallback: downloadTask.countOfBytesReceived),
                metadata: DownloadAppMetadata(
                    bundleId: storeItem.metadata.bundleId,
                    bundleDisplayName: storeItem.metadata.bundleDisplayName,
                    bundleShortVersionString: storeItem.metadata.bundleShortVersionString,
                    softwareVersionExternalIdentifier: storeItem.metadata.softwareVersionExternalIdentifier,
                    softwareVersionExternalIdentifiers: storeItem.metadata.softwareVersionExternalIdentifiers
                ),
                sinfs: storeItem.sinfs,
                expectedMD5: storeItem.md5
            )
            Task { @MainActor in
                IPAProcessor.shared.processIPA(at: destinationURL, withSinfs: storeItem.sinfs) { processingResult in
                switch processingResult {
                case .success(let processedIPA):
                    Task {
                        do {
                            guard let metadata = result.metadata else {
                                self.safeComplete(downloadId: downloadId, result: .success(result))
                                return
                            }
                            let finalIPA = try await self.generateiTunesMetadata(
                                for: processedIPA.path,
                                bundleId: metadata.bundleId,
                                displayName: metadata.bundleDisplayName,
                                version: metadata.bundleShortVersionString,
                                externalVersionId: Int(metadata.softwareVersionExternalIdentifier) ?? 0,
                                externalVersionIds: metadata.softwareVersionExternalIdentifiers
                            )
                            let finalResult = DownloadResult(
                                downloadId: result.downloadId,
                                fileURL: URL(fileURLWithPath: finalIPA),
                                fileSize: result.fileSize,
                                metadata: result.metadata,
                                sinfs: result.sinfs,
                                expectedMD5: result.expectedMD5
                            )
                            self.safeComplete(downloadId: downloadId, result: .success(finalResult))
                        } catch {
                            self.safeComplete(downloadId: downloadId, result: .success(result))
                        }
                    }
                case .failure(_):
                    self.safeComplete(downloadId: downloadId, result: .success(result))
                }
            }
            }
        } catch {
            safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_move_failed".localized(error.localizedDescription))))
        }
    }
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let captured: WriteCapture? = locked {
            guard let downloadId = self.downloadId(for: downloadTask),
                  sessions[downloadId]?.progressHandler != nil,
                  sessions[downloadId]?.startedAt != nil else {
                return nil
            }
            return WriteCapture(
                pipeline: progressPipeline(for: downloadId),
                bytes: totalBytesWritten,
                totalBytes: totalBytesExpectedToWrite,
                isFinal: totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite
            )
        }
        guard let captured else { return }
        captured.pipeline.send(
            bytes: captured.bytes,
            totalBytes: captured.totalBytes,
            activeConnections: 0
        )
        if captured.isFinal {
            captured.pipeline.complete()
        }
    }
    private func findDownloadedFile(
        downloadId: String,
        location: URL,
        destinationURL: URL,
        expectedSize: Int64
    ) -> URL? {
        let fileManager = FileManager.default
        let tempDir = NSTemporaryDirectory()
        let cachesDir = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first ?? ""
        let libraryDir = NSSearchPathForDirectoriesInDomains(.libraryDirectory, .userDomainMask, true).first ?? ""
        let docsDir = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
        var searchPaths: [String] = []
        let standardPaths = [
            tempDir + location.lastPathComponent,
            tempDir + "\(downloadId).tmp",
            tempDir + "\(downloadId).download",
            cachesDir + "/\(location.lastPathComponent)",
            cachesDir + "/\(downloadId).tmp",
            cachesDir + "/\(downloadId).download",
            cachesDir + "/com.apple.nsurlsessiond/Downloads/\(location.lastPathComponent)",
            cachesDir + "/com.apple.nsurlsessiond/Downloads/\(downloadId)",
            cachesDir + "/com.apple.CFNetworkDownload_\(downloadId).tmp",
            libraryDir + "/Caches/\(location.lastPathComponent)",
            libraryDir + "/Caches/\(downloadId).tmp",
            libraryDir + "/Caches/com.apple.nsurlsessiond/Downloads/\(location.lastPathComponent)",
            libraryDir + "/Caches/com.apple.CFNetworkDownload_\(downloadId).tmp",
            destinationURL.path + ".download",
            destinationURL.deletingLastPathComponent().path + "/\(location.lastPathComponent)",
            destinationURL.deletingLastPathComponent().path + "/\(downloadId).tmp",
            docsDir + "/\(location.lastPathComponent)",
            docsDir + "/\(downloadId).tmp",
            docsDir + "/Downloads/\(location.lastPathComponent)"
        ]
        searchPaths.append(contentsOf: standardPaths)
        let isTrollStore = EnvironmentDetector.shared.isTrollStore
        let isJailbroken = EnvironmentDetector.shared.isJailbroken
        if isTrollStore || isJailbroken {
            let bundleId = Bundle.main.bundleIdentifier ?? ""
            let trollStorePaths = [
                "/var/mobile/Library/Caches/\(location.lastPathComponent)",
                "/var/mobile/Library/Caches/com.apple.nsurlsessiond/Downloads/\(location.lastPathComponent)",
                "/private/var/mobile/Library/Caches/\(location.lastPathComponent)",
                "/private/var/mobile/Library/Caches/com.apple.nsurlsessiond/Downloads/\(location.lastPathComponent)",
                "/var/mobile/Containers/Data/Application/\(bundleId)/tmp/\(location.lastPathComponent)",
                "/var/mobile/Containers/Data/Application/\(bundleId)/Library/Caches/\(location.lastPathComponent)",
                "/var/tmp/\(location.lastPathComponent)",
                "/private/var/tmp/\(location.lastPathComponent)",
                "/tmp/\(location.lastPathComponent)",
                "/var/mobile/tmp/\(location.lastPathComponent)",
                "/private/var/mobile/tmp/\(location.lastPathComponent)"
            ]
            searchPaths.append(contentsOf: trollStorePaths)
        }
        for path in searchPaths {
            if fileManager.fileExists(atPath: path) {
                do {
                    let attrs = try fileManager.attributesOfItem(atPath: path)
                    let fileSize = attrs[.size] as? Int64 ?? 0
                    if expectedSize > 0 {
                        let sizeDiff = abs(fileSize - expectedSize)
                        let sizeRatio = Double(sizeDiff) / Double(expectedSize)
                        if sizeRatio < 0.05 {
                            return URL(fileURLWithPath: path)
                        } else {
                        }
                    } else {
                        return URL(fileURLWithPath: path)
                    }
                } catch {
                    if fileManager.fileExists(atPath: path) {
                        return URL(fileURLWithPath: path)
                    }
                }
            }
        }
        if let deepSearchResult = deepSearchForFile(
            in: cachesDir,
            expectedSize: expectedSize,
            downloadId: downloadId,
            locationLastPath: location.lastPathComponent
        ) {
            return deepSearchResult
        }
        if isTrollStore || isJailbroken {
            let systemCacheDirs = [
                "/var/mobile/Library/Caches",
                "/private/var/mobile/Library/Caches"
            ]
            for dir in systemCacheDirs {
                if let result = deepSearchForFile(
                    in: dir,
                    expectedSize: expectedSize,
                    downloadId: downloadId,
                    locationLastPath: location.lastPathComponent
                ) {
                    return result
                }
            }
        }
        return nil
    }
    private func deepSearchForFile(
        in directory: String,
        expectedSize: Int64,
        downloadId: String,
        locationLastPath: String
    ) -> URL? {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(atPath: directory) else {
            return nil
        }
        var candidates: [(path: String, size: Int64)] = []
        let maxCandidates = 50
        var checkedCount = 0
        let maxCheck = 500
        while let filePath = enumerator.nextObject() as? String, checkedCount < maxCheck {
            checkedCount += 1
            let fullPath = (directory as NSString).appendingPathComponent(filePath)
            let fileName = (fullPath as NSString).lastPathComponent
            let isPossibleMatch = fileName.contains(locationLastPath)
                || fileName.contains(downloadId)
                || fileName.hasSuffix(".ipa")
                || fileName.hasSuffix(".tmp")
                || fileName.hasSuffix(".download")
            if isPossibleMatch {
                do {
                    let attrs = try fileManager.attributesOfItem(atPath: fullPath)
                    let fileSize = attrs[.size] as? Int64 ?? 0
                    if expectedSize > 0 {
                        let sizeDiff = abs(fileSize - expectedSize)
                        let sizeRatio = Double(sizeDiff) / Double(expectedSize)
                        if sizeRatio < 0.05 {
                            return URL(fileURLWithPath: fullPath)
                        } else if sizeRatio < 0.3 {
                            candidates.append((fullPath, fileSize))
                        }
                    } else {
                        candidates.append((fullPath, fileSize))
                    }
                } catch {
                    continue
                }
            }
            if candidates.count >= maxCandidates {
                break
            }
        }
        if !candidates.isEmpty {
            let bestMatch = candidates.min { abs($0.size - expectedSize) < abs($1.size - expectedSize) }
            if let best = bestMatch {
                return URL(fileURLWithPath: best.path)
            }
        }
        return nil
    }
    private func lastResortFileSearch(expectedSize: Int64, downloadId: String) -> URL? {
        let fileManager = FileManager.default
        let tempDir = NSTemporaryDirectory()
        let cachesDir = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first ?? ""
        let libraryDir = NSSearchPathForDirectoriesInDomains(.libraryDirectory, .userDomainMask, true).first ?? ""
        let docsDir = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
        var searchDirs = [tempDir, cachesDir, libraryDir + "/Caches", docsDir]
        let isTrollStore = EnvironmentDetector.shared.isTrollStore
        let isJailbroken = EnvironmentDetector.shared.isJailbroken
        if isTrollStore || isJailbroken {
            searchDirs.append(contentsOf: [
                "/var/tmp",
                "/private/var/tmp",
                "/tmp",
                "/var/mobile/Library/Caches",
                "/private/var/mobile/Library/Caches"
            ])
        }
        var candidates: [(path: String, size: Int64, modDate: Date)] = []
        for dir in searchDirs {
            guard let enumerator = fileManager.enumerator(atPath: dir) else { continue }
            var checked = 0
            while let filePath = enumerator.nextObject() as? String, checked < 1000 {
                checked += 1
                let fullPath = (dir as NSString).appendingPathComponent(filePath)
                let fileName = (fullPath as NSString).lastPathComponent
                let isPossible = fileName.hasSuffix(".ipa")
                    || fileName.hasSuffix(".tmp")
                    || fileName.hasSuffix(".download")
                    || fileName.contains("CFNetwork")
                    || fileName.contains("nsurlsession")
                    || fileName.contains(downloadId)
                guard isPossible else { continue }
                do {
                    let attrs = try fileManager.attributesOfItem(atPath: fullPath)
                    let fileSize = attrs[.size] as? Int64 ?? 0
                    let modDate = attrs[.modificationDate] as? Date ?? Date.distantPast
                    if expectedSize > 0 {
                        let sizeDiff = abs(fileSize - expectedSize)
                        let sizeRatio = Double(sizeDiff) / Double(expectedSize)
                        if sizeRatio < 0.5 {
                            candidates.append((fullPath, fileSize, modDate))
                        }
                    } else if fileSize > 1024 * 1024 {
                        candidates.append((fullPath, fileSize, modDate))
                    }
                } catch {
                    continue
                }
            }
        }
        if !candidates.isEmpty {
            candidates.sort { $0.modDate > $1.modDate }
            if expectedSize > 0 {
                candidates.sort { abs($0.size - expectedSize) < abs($1.size - expectedSize) }
            }
            if let best = candidates.first {
                return URL(fileURLWithPath: best.path)
            }
        }
        return nil
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let downloadId = dataTask.taskDescription, !downloadId.isEmpty else {
            completionHandler(.allow)
            return
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let responseError = NSError(domain: "DownloadManager", code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "dl_err_failed_detail".localized("HTTP \(http.statusCode)")])
            locked { foregroundTransfer(downloadId).responseError = responseError }
            completionHandler(.cancel)
            dataTask.cancel()
            return
        }
        let expectedSize = response.expectedContentLength
        locked { foregroundTransfer(downloadId).expectedSize = expectedSize }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var writeFailure: NSError?
        let captured: WriteCapture? = locked {
            guard let downloadId = dataTask.taskDescription, !downloadId.isEmpty else { return nil }
            guard sessions[downloadId]?.progressHandler != nil,
                  sessions[downloadId]?.startedAt != nil else { return nil }
            if let fileHandle = sessions[downloadId]?.foreground?.fileHandle {
                do {
                    try fileHandle.seekToEnd()
                    try fileHandle.write(contentsOf: data)
                    foregroundTransfer(downloadId).written = (sessions[downloadId]?.foreground?.written ?? 0) + Int64(data.count)
                } catch {
                    writeFailure = NSError(domain: "DownloadManager", code: -4, userInfo: [NSLocalizedDescriptionKey: "dl_err_write_failed".localized(error.localizedDescription)])
                }
            }
            let written = sessions[downloadId]?.foreground?.written ?? 0
            let expected = sessions[downloadId]?.foreground?.expectedSize ?? 0
            return WriteCapture(
                pipeline: progressPipeline(for: downloadId),
                bytes: written,
                totalBytes: expected,
                isFinal: expected > 0 && written >= expected
            )
        }
        if let writeFailure {
            dataTask.cancel()
            handleDirectDownloadCompletion(downloadId: dataTask.taskDescription ?? "", error: writeFailure)
            return
        }
        guard let captured else { return }
        captured.pipeline.send(
            bytes: captured.bytes,
            totalBytes: captured.totalBytes,
            activeConnections: 1
        )
        if captured.isFinal {
            captured.pipeline.complete()
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let dataTask = task as? URLSessionDataTask, let tid = dataTask.taskDescription, !tid.isEmpty {
            handleDirectDownloadCompletion(downloadId: tid, error: error)
            return
        }
        guard let downloadTask = task as? URLSessionDownloadTask else { return }
        let captured: CompleteCapture? = locked {
            guard let downloadId = self.downloadId(for: downloadTask),
                  let destinationURL = sessions[downloadId]?.destination,
                  let storeItem = sessions[downloadId]?.storeItem else {
                return nil
            }
            if sessions[downloadId]?.isRetrying == true || sessions[downloadId]?.isCompleted == true {
                return nil
            }
            return CompleteCapture(id: downloadId, destination: destinationURL, storeItem: storeItem)
        }
        guard let captured else { return }
        let downloadId = captured.id
        let destinationURL = captured.destination
        let storeItem = captured.storeItem
        if let error = error {
            if let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                locked { sessionState(downloadId).resumeData = resumeData }
            }
            let errorCode = (error as NSError).code
            let isDecodingFailure = errorCode == NSURLErrorDownloadDecodingFailedMidStream
                || errorCode == NSURLErrorDownloadDecodingFailedToComplete
            if isDecodingFailure {
                locked { sessions[downloadId]?.resumeData = nil }
                deleteResumeData(for: downloadId)
                if let salvaged = lastResortFileSearch(
                    expectedSize: expectedReceiveSize(downloadTask),
                    downloadId: downloadId
                ) {
                    NSLog("[Download] \(downloadId) decoding failure \(errorCode), salvaged complete file")
                    self.urlSession(session, downloadTask: downloadTask, didFinishDownloadingTo: salvaged)
                    return
                }
                let shouldForegroundRetry: Bool = locked {
                    if sessions[downloadId]?.autoRetried == true { return false }
                    sessionState(downloadId).autoRetried = true
                    return true
                }
                if shouldForegroundRetry {
                    NSLog("[Download] \(downloadId) decoding failure \(errorCode), switching to foreground data task")
                    Task { @MainActor in
                        self.locked { self.sessionState(downloadId).isRetrying = true }
                        self.retryWithForegroundDownload(
                            downloadId: downloadId,
                            storeItem: storeItem,
                            destinationURL: destinationURL
                        )
                    }
                    return
                }
            }
            let received = downloadTask.countOfBytesReceived
            let expected = downloadTask.countOfBytesExpectedToReceive
            let allBytesReceived = expected > 0 && received >= expected
            let shouldTailRetry: Bool = locked { allBytesReceived && !isDecodingFailure && sessions[downloadId]?.autoRetried != true }
            if shouldTailRetry {
                NSLog("[Download] \(downloadId) \(received)/\(expected) tail error, retry once")
                autoRetryBackgroundDownload(downloadId: downloadId)
                return
            }
            if let nsError = error as NSError? {
                if nsError.domain == NSURLErrorDomain {
                    switch nsError.code {
                    case NSURLErrorNotConnectedToInternet:
                        safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "dl_err_offline".localized]))))
                    case NSURLErrorTimedOut:
                        safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "dl_err_timeout".localized]))))
                    case NSURLErrorCancelled:
                        safeComplete(downloadId: downloadId, result: .failure(.unknownError("download_cancelled".localized)))
                    default:
                        let shouldResumeRetry: Bool = locked {
                            !isDecodingFailure && sessions[downloadId]?.autoRetried != true && sessions[downloadId]?.resumeData != nil
                        }
                        if shouldResumeRetry {
                            NSLog("[Download] \(downloadId) NSURLError \(nsError.code), retry once")
                            autoRetryBackgroundDownload(downloadId: downloadId)
                            return
                        }
                        safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: nsError.code, userInfo: [NSLocalizedDescriptionKey: "dl_err_failed_detail".localized("NSURLError \(nsError.code), \(responseDetail(downloadTask))")]))))
                    }
                } else if nsError.domain == "NSCocoaErrorDomain" {
                    safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_file_operation".localized)))
                } else {
                    safeComplete(downloadId: downloadId, result: .failure(.unknownError("dl_err_unknown_during".localized)))
                }
            } else {
                safeComplete(downloadId: downloadId, result: .failure(.unknownError("dl_err_failed_detail".localized(error.localizedDescription))))
            }
        }
    }
    private func responseDetail(_ task: URLSessionTask) -> String {
        guard let http = task.response as? HTTPURLResponse else {
            return "no-response recv=\(task.countOfBytesReceived)/\(task.countOfBytesExpectedToReceive)"
        }
        let encoding = http.value(forHTTPHeaderField: "Content-Encoding") ?? "-"
        let transfer = http.value(forHTTPHeaderField: "Transfer-Encoding") ?? "-"
        let length = http.value(forHTTPHeaderField: "Content-Length") ?? "-"
        let cache = http.value(forHTTPHeaderField: "X-Cache") ?? "-"
        let host = http.url?.host ?? "-"
        return "HTTP \(http.statusCode) enc=\(encoding) te=\(transfer) len=\(length) recv=\(task.countOfBytesReceived)/\(task.countOfBytesExpectedToReceive) cache=\(cache) host=\(host)"
    }
    private func autoRetryBackgroundDownload(downloadId: String) {
        let allowed = locked { () -> Bool in
            guard sessions[downloadId]?.autoRetried != true else { return false }
            sessionState(downloadId).autoRetried = true
            return true
        }
        guard allowed else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let captured: (storeItem: DownloadStoreItem, destination: URL, progress: @Sendable (DownloadProgress) -> Void, completion: @Sendable (Result<DownloadResult, DownloadError>) -> Void)? = self.locked {
                guard let storeItem = self.sessions[downloadId]?.storeItem,
                      let destination = self.sessions[downloadId]?.destination,
                      let progressHandler = self.sessions[downloadId]?.progressHandler,
                      let completion = self.sessions[downloadId]?.completionHandler else { return nil }
                self.sessionState(downloadId).backgroundTask = nil
                return (storeItem, destination, progressHandler, completion)
            }
            guard let captured else { return }
            let storeItem = captured.storeItem
            let destination = captured.destination
            let progressHandler = captured.progress
            let completion = captured.completion
            await self.startFileDownload(
                downloadId: downloadId,
                storeItem: storeItem,
                destinationURL: destination,
                maxConnections: DownloadConnectionSettings.defaultValue,
                progressHandler: progressHandler,
                completion: completion
            )
        }
    }
    private func handleDirectDownloadCompletion(downloadId: String, error: Error?) {
        let hasContext: Bool = locked {
            guard sessions[downloadId]?.destination != nil,
                  sessions[downloadId]?.storeItem != nil else { return false }
            if let fileHandle = sessions[downloadId]?.foreground?.fileHandle {
                try? fileHandle.close()
                sessions[downloadId]?.foreground?.fileHandle = nil
            }
            return true
        }
        guard hasContext else {
            NSLog("[Download] \(downloadId) 完成回调缺少目标或元数据，放弃本次下载")
            safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_local_file_missing".localized)))
            return
        }
        if let error = error {
            let nsError = error as NSError
            if let storedError = locked({ takeForegroundResponseError(downloadId) }) {
                safeComplete(downloadId: downloadId, result: .failure(.networkError(storedError)))
                return
            }
            let received: Int64 = locked { sessions[downloadId]?.foreground?.written ?? 0 }
            let expected: Int64 = locked { sessions[downloadId]?.foreground?.expectedSize ?? 0 }
            // Salvage fully-received data only for non-cancel errors: an explicit
            // cancel must stay cancelled, not flip to completed at finalize.
            let salvaged = expected > 0 && received >= expected && nsError.code != NSURLErrorCancelled
            if salvaged {
                NSLog("[Download] \(downloadId) \(nsError.domain)/\(nsError.code) but \(received)/\(expected) received")
            } else if nsError.domain == NSURLErrorDomain {
                switch nsError.code {
                case NSURLErrorNotConnectedToInternet:
                    safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "dl_err_offline".localized]))))
                case NSURLErrorTimedOut:
                    safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "dl_err_timeout".localized]))))
                case NSURLErrorCancelled:
                    safeComplete(downloadId: downloadId, result: .failure(.unknownError("download_cancelled".localized)))
                default:
                    safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: nsError.code, userInfo: [NSLocalizedDescriptionKey: "dl_err_failed_detail".localized("NSURLError \(nsError.code)")]))))
                }
                return
            } else {
                safeComplete(downloadId: downloadId, result: .failure(.unknownError("dl_err_failed_detail".localized(error.localizedDescription))))
                return
            }
        }
        var downloadedFileSize: Int64 = 0
        let recordedTempFile: URL? = locked { sessions[downloadId]?.foreground?.tempFileURL }
        if let tempFileURL = recordedTempFile,
           FileManager.default.fileExists(atPath: tempFileURL.path),
           let fileSize = try? FileManager.default.attributesOfItem(atPath: tempFileURL.path)[.size] as? NSNumber,
           fileSize.int64Value > 0 {
            downloadedFileSize = fileSize.int64Value
        }
        guard let tempFileURL = recordedTempFile,
              FileManager.default.fileExists(atPath: tempFileURL.path),
              downloadedFileSize > 0 else {
            safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_empty_data".localized)))
            return
        }
        let expectedSize: Int64 = locked { sessions[downloadId]?.foreground?.expectedSize ?? 0 }
        finalizeDownloadedFile(
            downloadId: downloadId,
            tempFileURL: tempFileURL,
            downloadedFileSize: downloadedFileSize,
            expectedSize: expectedSize
        )
    }
    private func finalizeDownloadedFile(downloadId: String, tempFileURL: URL, downloadedFileSize: Int64, expectedSize: Int64) {
        let captured: (destination: URL, storeItem: DownloadStoreItem)? = locked {
            guard let destinationURL = sessions[downloadId]?.destination,
                  let storeItem = sessions[downloadId]?.storeItem else { return nil }
            return (destinationURL, storeItem)
        }
        guard let destinationURL = captured?.destination,
              let storeItem = captured?.storeItem else {
            safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_local_file_missing".localized)))
            return
        }
        if expectedSize > 0, downloadedFileSize != expectedSize {
            safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: -3, userInfo: [NSLocalizedDescriptionKey: "dl_err_size_mismatch".localized(downloadedFileSize, expectedSize)]))))
            return
        }
        let expectedMD5 = storeItem.md5
        if !expectedMD5.isEmpty,
           !verifyFileIntegrity(fileURL: tempFileURL, expectedMD5: expectedMD5) {
            safeComplete(downloadId: downloadId, result: .failure(.networkError(NSError(domain: "DownloadManager", code: -4, userInfo: [NSLocalizedDescriptionKey: "dl_err_checksum_failed".localized]))))
            return
        }
        _ = locked { takeForegroundResponseError(downloadId) }
        do {
            let targetDirectory = destinationURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: targetDirectory.path) {
                try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true, attributes: nil)
            }
            let tempTargetURL = destinationURL.appendingPathExtension("tmp")
            if FileManager.default.fileExists(atPath: tempTargetURL.path) {
                try FileManager.default.removeItem(at: tempTargetURL)
            }
            try FileManager.default.moveItem(at: tempFileURL, to: tempTargetURL)
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                do {
                    _ = try FileManager.default.replaceItemAt(
                        destinationURL,
                        withItemAt: tempTargetURL,
                        backupItemName: nil,
                        options: []
                    )
                } catch {
                    try? FileManager.default.removeItem(at: destinationURL)
                    try FileManager.default.moveItem(at: tempTargetURL, to: destinationURL)
                }
            } else {
                try FileManager.default.moveItem(at: tempTargetURL, to: destinationURL)
            }
            let result = DownloadResult(
                downloadId: downloadId,
                fileURL: destinationURL,
                fileSize: downloadedFileSize,
                metadata: DownloadAppMetadata(
                    bundleId: storeItem.metadata.bundleId,
                    bundleDisplayName: storeItem.metadata.bundleDisplayName,
                    bundleShortVersionString: storeItem.metadata.bundleShortVersionString,
                    softwareVersionExternalIdentifier: storeItem.metadata.softwareVersionExternalIdentifier,
                    softwareVersionExternalIdentifiers: storeItem.metadata.softwareVersionExternalIdentifiers
                ),
                sinfs: storeItem.sinfs,
                expectedMD5: storeItem.md5
            )
            Task { @MainActor in
                IPAProcessor.shared.processIPA(at: destinationURL, withSinfs: storeItem.sinfs) { processingResult in
                    switch processingResult {
                    case .success(let processedIPA):
                        Task {
                            do {
                                guard let metadata = result.metadata else {
                                    self.safeComplete(downloadId: downloadId, result: .success(result))
                                    return
                                }
                                let finalIPA = try await self.generateiTunesMetadata(
                                    for: processedIPA.path,
                                    bundleId: metadata.bundleId,
                                    displayName: metadata.bundleDisplayName,
                                    version: metadata.bundleShortVersionString,
                                    externalVersionId: Int(metadata.softwareVersionExternalIdentifier) ?? 0,
                                    externalVersionIds: metadata.softwareVersionExternalIdentifiers
                                )
                                let finalResult = DownloadResult(
                                    downloadId: result.downloadId,
                                    fileURL: URL(fileURLWithPath: finalIPA),
                                    fileSize: result.fileSize,
                                    metadata: result.metadata,
                                    sinfs: result.sinfs,
                                    expectedMD5: result.expectedMD5
                                )
                                self.safeComplete(downloadId: downloadId, result: .success(finalResult))
                            } catch {
                                self.safeComplete(downloadId: downloadId, result: .success(result))
                            }
                        }
                    case .failure(_):
                        self.safeComplete(downloadId: downloadId, result: .success(result))
                    }
                }
            }
        } catch {
            safeComplete(downloadId: downloadId, result: .failure(.fileSystemError("dl_err_write_failed".localized(error.localizedDescription))))
        }
    }
}
enum DownloadByteFormatter {
    static let file: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()
}
struct DownloadProgress {
    let downloadId: String
    let bytesDownloaded: Int64
    let totalBytes: Int64
    let progress: Double
    let speed: Double
    let remainingTime: TimeInterval
    let status: DownloadStatus
    var activeConnections: Int = 0
    var formattedProgress: String {
        return String(format: "%.1f%%", progress * 100)
    }
    var formattedSize: String {
        let formatter = DownloadByteFormatter.file
        return "\(formatter.string(fromByteCount: bytesDownloaded)) / \(formatter.string(fromByteCount: totalBytes))"
    }
    var formattedSpeed: String {
        return "\(DownloadByteFormatter.file.string(fromByteCount: Int64(speed)))/s"
    }
    var formattedRemainingTime: String {
        if remainingTime <= 0 {
            return "--:--"
        }
        let hours = Int(remainingTime) / 3600
        let minutes = (Int(remainingTime) % 3600) / 60
        let seconds = Int(remainingTime) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }
}
struct DownloadResult {
    let downloadId: String
    let fileURL: URL
    let fileSize: Int64
    var metadata: DownloadAppMetadata?
    var sinfs: [DownloadSinfInfo]?
    var expectedMD5: String?
}
enum DownloadError: LocalizedError {
    case invalidURL(String)
    case appNotFound(String)
    case licenseError(String)
    case authenticationError(String)
    case downloadNotFound(String)
    case fileSystemError(String)
    case integrityCheckFailed(String)
    case licenseCheckFailed(String)
    case networkError(Error)
    case unknownError(String)
    var errorDescription: String? {
        switch self {
        case .invalidURL(let message):
            return "dl_err_invalid_url_generic".localized(message)
        case .appNotFound(let message):
            return "dl_err_app_not_found".localized(message)
        case .licenseError(let message):
            return "dl_err_license_error".localized(message)
        case .authenticationError(let message):
            return "dl_err_auth_error".localized(message)
        case .downloadNotFound(let message):
            return "dl_err_download_not_found".localized(message)
        case .fileSystemError(let message):
            return "dl_err_file_system".localized(message)
        case .integrityCheckFailed(let message):
            return "dl_err_integrity_check".localized(message)
        case .licenseCheckFailed(let message):
            return "dl_err_license_check".localized(message)
        case .networkError(let error):
            return "dl_err_network".localized(error.localizedDescription)
        case .unknownError(let message):
            return "dl_err_unknown_detail".localized(message)
        }
    }
}
extension DownloadError {
    var isHTTPAuthFailure: Bool {
        switch self {
        case .networkError(let inner):
            if let statusError = inner as? HTTPStatusError, statusError.code == 401 || statusError.code == 403 {
                return true
            }
            let ns = inner as NSError
            if ns.domain == "DownloadManager", ns.code == 401 || ns.code == 403 {
                return true
            }
            if ns.domain == "MisterDownloader" {
                let text = ns.localizedDescription
                return text.contains("HTTP") && (text.contains("401") || text.contains("403"))
            }
            return false
        default:
            return false
        }
    }
}
extension AppStoreDownloadManager {
    private func generateiTunesMetadata(
        for ipaPath: String,
        bundleId: String,
        displayName: String,
        version: String,
        externalVersionId: Int,
        externalVersionIds: [Int]?
    ) async throws -> String {
        let metadataDict: [String: Any] = [
            "appleId": bundleId,
            "artistId": 0,
            "artistName": displayName,
            "bundleId": bundleId,
            "bundleVersion": version,
            "copyright": "Copyright © 2025",
            "drmVersionNumber": 0,
            "fileExtension": "ipa",
            "fileName": "\(displayName).ipa",
            "genre": "Productivity",
            "genreId": 6007,
            "itemId": 0,
            "itemName": displayName,
            "kind": "software",
            "playlistName": "iOS Apps",
            "price": 0.0,
            "priceDisplay": "Free",
            "rating": "4+",
            "releaseDate": "2025-01-01T00:00:00Z",
            "s": 143441,
            "softwareIcon57x57URL": "",
            "softwareIconNeedsShine": false,
            "softwareSupportedDeviceIds": [1, 2],
            "softwareVersionBundleId": bundleId,
            "softwareVersionExternalIdentifier": externalVersionId,
            "softwareVersionExternalIdentifiers": externalVersionIds ?? [],
            "subgenres": [],
            "vendorId": 0,
            "versionRestrictions": 0
        ]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: metadataDict,
            format: .xml,
            options: 0
        )
        let success = ZipWriter.add([("iTunesMetadata.plist", plistData)], to: URL(fileURLWithPath: ipaPath))
        guard success else {
            throw NSError(domain: "iTunesMetadataProcessing", code: 1, userInfo: [NSLocalizedDescriptionKey: "dl_err_metadata_plist".localized])
        }
        return ipaPath
    }
}
