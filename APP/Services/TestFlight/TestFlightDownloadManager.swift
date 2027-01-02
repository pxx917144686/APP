import Foundation
import Combine
import Security
import SwiftUI
import Nuke
import AppleAuth

struct TestFlightApp: Identifiable, Hashable, Codable {
    var bundle: String
    let name: String
    let appID: String?
    var version: String? = nil
    var iconURL: URL? = nil
    var developerName: String? = nil
    var buildCount: Int? = nil
    var availability: TFAppAvailability? = nil
    var incompatiblePlatforms: [String]? = nil
    var iconColors: TFIconColors? = nil
    var detail: TFAppDetail? = nil

    init(bundle: String, name: String, appID: String?, version: String? = nil, iconURL: URL? = nil,
         developerName: String? = nil, buildCount: Int? = nil) {
        self.bundle = bundle
        self.name = name
        self.appID = appID
        self.version = version
        self.iconURL = iconURL
        self.developerName = developerName
        self.buildCount = buildCount
    }

    var id: String { appID ?? (bundle.isEmpty ? name : bundle) }

    mutating func apply(detail: TFAppDetail) {
        self.detail = detail
        availability = detail.availability ?? availability
        incompatiblePlatforms = detail.incompatiblePlatforms
        if (developerName ?? "").isEmpty, !detail.developerName.isEmpty {
            developerName = detail.developerName
        }
        if iconColors == nil {
            iconColors = detail.iconAsset?.colors
        }
        if iconURL == nil, let template = detail.iconAsset?.urlTemplate,
           let resolved = TFIcon.url(from: template, side: 128) {
            iconURL = resolved
            if let appID, !appID.isEmpty {
                TFIcon.remember(appID: appID, url: resolved)
            }
        }
        if (version ?? "").isEmpty, !detail.shortVersion.isEmpty {
            version = detail.shortVersion
        }
        let hasIOS = detail.platformBuilds?.contains { $0.platform.lowercased().contains("ios") } ?? false
        if !hasIOS {
            availability = detail.availability == .previouslyTested ? .previouslyTested : .incompatible
        }
    }
}

private struct StoredTestFlightSession: Codable {
    let body: Data
    let hardware20: Data
    let storefront: String
    let headers: [String: String]
    let dsid: String
    let storeCookies: [String: String]
    let sessionID: String
    let sessionDsid: String
    let account: String
    let baseHeaders: [String: String]
    let email: String?
    let apps: [TestFlightApp]
    let detailSyncedAt: Date?
}

@MainActor
final class TestFlightDownloadManager: ObservableObject {
    static let shared = TestFlightDownloadManager()

    @Published private(set) var imported = false
    @Published private(set) var isRestoringSession = true
    @Published private(set) var apps: [TestFlightApp] = []
    @Published private(set) var isLoading = false
    @Published private(set) var downloadingBundle: String?
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var builds: [TFBuild] = []
    // Version groups whose build list fetch failed; the expanded card shows a retry row.
    @Published private(set) var groupLoadFailures: Set<String> = []
    @Published private(set) var trainGroups: [TFTrainGroup] = []
    @Published private(set) var buildsBundle: String?
    @Published private(set) var isLoadingBuilds = false
    @Published var buildError: String?
    @Published private(set) var downloadingBuildID: String?
    private var transferHandles: [UUID: TFTransferHandle] = [:]

    private var activeDownloadBundles: Set<String> = []

    private var lastBuildIDByBundle: [String: String] = [:]
    private var buildsGeneration = 0
    private var catalogGeneration = 0

    private struct InstallMetadataEntry {
        let data: Data
        let fetchedAt: Date
    }
    private static let installMetadataTTL: TimeInterval = 5 * 60
    private var installMetadataCache: [String: InstallMetadataEntry] = [:]
    private var installMetadataTasks: [String: Task<Data, Error>] = [:]
    @Published var showsErrorAlert = false
    @Published private(set) var isValidatingCatalog = false
    @Published private(set) var lastOutput: URL?
    @Published private(set) var status: String?
    @Published private(set) var isLoggingIn = false
    @Published private(set) var appleIDLoggedIn = false
    @Published private(set) var accountEmail: String?
    @Published private(set) var settingsAccountEmail: String?
    @Published private(set) var preferredRegion: String = ""
    @Published var requiresCode = false
    @Published var error: String?

    private var client: TestFlightClient?
    private var swiftSession: SwiftTestFlightSession?
    private var device: Device?
    private var storeSession: StoreSession?
    private var codeContinuation: CheckedContinuation<String, Error>?
    private var codeRelay: TFLogin.CodeRelay?
    private var tfContext: TFContext?
    private var tfSession: TFSession?
    private var settingsAutoAttempted = false
    private var loadingIcons: Set<String> = []
    private var loadingDetails: Set<String> = []
    private var lastDetailSync: Date? = nil
    private var sessionDetailRefreshed = false

    private static let detailRefreshInterval: TimeInterval = 24 * 3600
    private let transport = TestFlightHTTPTransport()

    var diagnosticsURL: URL { transport.diagnosticsURL }

    private var sessionFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("TestFlight", isDirectory: true)
            .appendingPathComponent("session.json")
    }

    private var accountsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("TestFlight", isDirectory: true)
            .appendingPathComponent("Accounts", isDirectory: true)
    }

    private var lastAccountKey: String { "testflight_last_account" }
    private var regionKey: String { "testflight_region" }
    private var catalogETagStorageKey: String {
        "testflight_catalog_etag_" + (tfSession?.account ?? "default")
    }
    private var catalogETag: String? {
        get { UserDefaults.standard.string(forKey: catalogETagStorageKey) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: catalogETagStorageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: catalogETagStorageKey)
            }
        }
    }

    var effectiveStorefront: String? {
        let code = preferredRegion.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 2, let front = Apple.storeFrontCodeMap[code] else { return nil }
        return "\(front)-1,29"
    }

    var metadataRegion: String {
        preferredRegion.isEmpty ? (AppStore.this.selectedAccount?.countryCode ?? "US") : preferredRegion
    }

    private func storeFront(for context: TFContext) -> String {
        context.storefront
    }

    private func storeHeaders(for context: TFContext) -> [String: String] {
        context.headers
    }

    private func regionBound(_ context: TFContext) -> TFContext {
        guard let front = effectiveStorefront else { return context }
        return context.withStorefront(front)
    }

    func setPreferredRegion(_ code: String) {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let resolved = Apple.storeFrontCodeMap[normalized] != nil ? normalized : ""
        guard resolved != preferredRegion else { return }
        preferredRegion = resolved
        UserDefaults.standard.set(resolved, forKey: regionKey)
        transport.logStage("region: \(resolved.isEmpty ? "auto" : resolved) front \(effectiveStorefront ?? "-")")
        if imported, tfContext != nil {
            Task { await rebindRegionSession() }
        }
    }

    private func rebindRegionSession() async {
        guard let base = tfContext else { return }
        let bound = regionBound(base)
        do {
            let session = try await TFAPI.authenticate(context: bound, log: { [weak self] line in
                self?.transport.logStage(line)
            })
            tfContext = bound
            tfSession = session
            saveStoredSession()
            transport.logStage("region: TF session rebound to \(bound.storefront)")
            await refreshCatalog()
        } catch {
            transport.logStage("region: TF session rebind failed \(error.localizedDescription)")
            self.error = error.localizedDescription
        }
    }

    private func reauthenticateCurrentContext() async throws {
        guard let context = tfContext else { return }
        let session = try await TFAPI.authenticate(context: context, log: { [weak self] line in
            self?.transport.logStage(line)
        })
        tfSession = session
        saveStoredSession()
        transport.logStage("TF session refreshed after 401")
    }

    private func withSessionRetry<T>(_ operation: @escaping () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch let error as TFError {
            guard case let .http(status, _, _) = error, status == 401 || status == 403 else { throw error }
            try await reauthenticateCurrentContext()
            return try await operation()
        }
    }

    @Published private(set) var savedAccountEmails: [String] = []

    private func accountSnapshotURL(_ email: String) -> URL {
        let safe = email.lowercased().replacingOccurrences(of: "/", with: "_")
        return accountsDirectory.appendingPathComponent(safe + ".json")
    }

    private func loadSavedAccountEmails() {
        let files = (try? FileManager.default.contentsOfDirectory(at: accountsDirectory, includingPropertiesForKeys: nil)) ?? []
        savedAccountEmails = files
            .filter { $0.pathExtension == "json" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    private var storedSessionURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("TestFlight", isDirectory: true)
            .appendingPathComponent("tf-session.json")
    }

    var outputDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TestFlight", isDirectory: true)
    }

    private var deviceDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("TestFlight", isDirectory: true)
            .appendingPathComponent("device-v2", isDirectory: true)
    }

    private init() {
        preferredRegion = UserDefaults.standard.string(forKey: "testflight_region") ?? ""
        if restoreStoredSession() {
            isRestoringSession = false
            Task { [weak self] in
                try? await self?.reauthenticateCurrentContext()
            }
            if !ProcessInfo.processInfo.arguments.contains("-noCatalogRefresh") {
                Task { await refreshCatalog() }
            }
        } else {
            Task { await restoreSession() }
        }
    }

    func importSession(from url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            transport.logStage("Import TestFlight session \(url.lastPathComponent)")
            let data = try Data(contentsOf: url)
            let client = try await makeClient(from: data)
            try? await self.client?.close()
            self.client = client
            imported = true
            appleIDLoggedIn = false
            storeSession = nil
            status = nil
            lastOutput = nil
            try persistSession(data)
            await refreshCatalog()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func login(email: String, password: String) async {
        showsErrorAlert = true
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty, !password.isEmpty else {
            error = "testflight_login_empty".localized
            return
        }
        guard !isLoggingIn else { return }
        isLoggingIn = true
        defer { isLoggingIn = false }

        do {
            transport.logStage("TestFlight sign-in start \(email)")
            let relay = TFLogin.CodeRelay(onRequest: { [weak self] in
                Task { @MainActor in self?.requiresCode = true }
            })
            codeRelay = relay
            let context = try await TFLogin.signIn(
                email: email,
                password: password,
                relay: relay,
                log: { [weak self] line in
                    self?.transport.logStage(line)
                }
            )
            transport.logStage("TestFlight context ready")
            let bound = regionBound(context)
            tfContext = bound
            let session = try await TFAPI.authenticate(context: bound, log: { [weak self] line in
                self?.transport.logStage(line)
            })
            tfSession = session
            transport.logStage("TestFlight session ready")
            if let features = try? StoreSupport.features() {
                transport.logStage("AppleAuth features: \(features)")
            }
            let catalogResult = try await TFAPI.catalogConditional(session: session, etag: nil, log: { [weak self] line in
                self?.transport.logStage(line)
            })
            if let etag = catalogResult.etag { catalogETag = etag }
            let betaApps = catalogResult.apps
            catalogGeneration += 1
            apps = betaApps.map { app in
                TestFlightApp(bundle: app.bundleID, name: app.name, appID: app.id,
                              version: app.latestVersion, iconURL: TFIcon.cached(appID: app.id),
                              developerName: app.developerName,
                              buildCount: app.buildCount > 0 ? app.buildCount : nil)
            }
            transport.logStage("TestFlight catalog: \(apps.count) apps")
            imported = true
            appleIDLoggedIn = true
            accountEmail = email
            UserDefaults.standard.set(email, forKey: lastAccountKey)
            saveStoredSession()
            loadSavedAccountEmails()
            Task { await self.preloadIcons() }
            Task { await self.filterUnavailableApps() }
            status = nil
            lastOutput = nil
            requiresCode = false
            showsErrorAlert = false
            saveStoredSession()
        } catch {
            cancelPendingCode()
            transport.logStage("TestFlight login failed: \(error.localizedDescription)")
            self.error = String(format: "testflight_error_session".localized, error.localizedDescription)
        }
    }

    private func loginAccount(device: Device, email: String, password: String,
                              verification: Verification) async throws -> AccountSession {
        var lastError: Error?
        for attempt in 1...2 {
            do {
                return try await device.login(email: email, password: password, verification: verification)
            } catch {
                lastError = error
                if attempt == 1, Self.is503(error) {
                    transport.logStage("Apple ID 503, retry \(attempt)")
                    try await Task.sleep(for: .seconds(1))
                    continue
                }
                throw error
            }
        }
        throw lastError ?? CancellationError()
    }

    private static func is503(_ error: Error) -> Bool {
        let text = error.localizedDescription.lowercased()
        return text.contains("503") || text.contains("service temporarily")
    }

    func loadLocalCatalogIfNeeded() {
        guard apps.isEmpty else { return }
        let file = outputDirectory.appendingPathComponent("catalog.json")
        guard let data = try? Data(contentsOf: file) else { return }
        let loaded = parseCatalog(data)
        guard !loaded.isEmpty else { return }
        catalogGeneration += 1
        apps = loaded
        status = String(format: "testflight_local_catalog_loaded".localized, loaded.count)
        transport.logStage("Local TestFlight catalog loaded: \(loaded.count) apps")
    }

    func autoLoginFromSettingsIfNeeded() async {
        guard !settingsAutoAttempted, !imported, !isLoggingIn else { return }
        guard let account = AppStore.this.selectedAccount else { return }
        settingsAutoAttempted = true
        settingsAccountEmail = account.email
        accountEmail = account.email
        isLoggingIn = true
        defer { isLoggingIn = false }
        transport.logStage("Settings account bridge start \(account.email)")
        do {
            let context = try await makeTestFlightContext(from: account)
            do {
                let client = try await TestFlightClient.fromStoreCookies(context, transport: transport.transport)
                transport.logStage("Settings account bridge native success")
                try? await self.client?.close()
                self.client = client
                swiftSession = nil
                imported = true
                appleIDLoggedIn = true
                status = nil
                lastOutput = nil
                let data = try await client.serialize()
                try persistSession(data)
                await refreshCatalog()
            } catch {
                transport.logStage("Native TestFlight unavailable: \(error.localizedDescription); using Swift session")
                let session = try await SwiftTestFlightSession.create(context: context, transport: transport)
                transport.logStage("Settings account bridge Swift session success")
                swiftSession = session
                client = nil
                imported = true
                appleIDLoggedIn = true
                status = nil
                lastOutput = nil
                await refreshCatalog()
            }
        } catch {
            transport.logStage("Settings account bridge failed: \(error.localizedDescription)")
            self.error = String(format: "testflight_error_settings".localized, error.localizedDescription)
        }
    }

    func retryTestFlightSession() async {
        await useSettingsAccount()
    }

    func useSettingsAccount() async {
        settingsAutoAttempted = false
        await autoLoginFromSettingsIfNeeded()
    }

    private func makeTestFlightContext(from account: Account) async throws -> Data {
        let guid = account.deviceGUID
        guard guid.count == 12, guid.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            transport.logStage("Settings bridge: invalid guid")
            throw TestFlightHTTPError.invalidAccount
        }
        transport.logStage("Settings bridge: guid \(guid), cookies \(account.cookies.count)")
        guard let proof = try await SAPSigner.shared.storeProofHeaders(guid: guid, useCache: true),
              let amdM = proof["X-Apple-AMD-M"], !amdM.isEmpty else {
            transport.logStage("Settings bridge: AMD-M proof unavailable")
            throw TestFlightHTTPError.missingProof
        }
        var cookies: [String: String] = [:]
        for raw in account.cookies {
            let fields = raw.components(separatedBy: ";")
            guard let first = fields.first else { continue }
            let pair = first.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { continue }
            let name = pair[0].trimmingCharacters(in: .whitespaces)
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty else { continue }
            if name == "X-Dsid" {
                cookies[name] = account.dsPersonId
                continue
            }
            if let suffix = name.split(separator: "-").last,
               suffix.count >= 6, suffix.allSatisfy({ $0.isNumber }),
               String(suffix) != account.dsPersonId {
                continue
            }
            cookies[name] = value
        }
        if cookies["X-Dsid"] == nil { cookies["X-Dsid"] = account.dsPersonId }
        transport.logStage("Settings bridge: cookie names \(cookies.keys.sorted().joined(separator: ","))")
        guard !cookies.isEmpty else {
            transport.logStage("Settings bridge: no cookies")
            throw TestFlightHTTPError.missingCookies
        }
        transport.logStage("Settings bridge: cookies \(cookies.count), proof ready")
        var bytes = [UInt8](repeating: 0, count: 20)
        bytes.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = SecRandomCopyBytes(kSecRandomDefault, buffer.count, base)
        }
        let udid = bytes.map { String(format: "%02x", $0) }.joined()
        let storeFront = account.storeResponse.storeFront.isEmpty ? "143441-1,29" : account.storeResponse.storeFront
        let headers: [String: String] = [
            "User-Agent": "Oasis/4.3.0 OasisBuild/659.1 iOS/17.6.1 model/iPhone12,1 hwp/t8030 build/21G101 (6; dt:189) AMS/1 TSE/0",
            "X-Apple-AMD": proof["X-Apple-AMD"] ?? "",
            "X-Apple-AMD-M": amdM,
            "X-Token": account.storeResponse.passwordToken,
            "X-Apple-Store-Front": storeFront,
            "X-Apple-Device-Model": "iPhone17,2",
            "X-Apple-TA-Device": "iPhone17,2",
            "X-Apple-TestFlight-iOS": "1",
            "X-Apple-Rosetta-Available": "0"
        ]
        let context: [String: Any] = [
            "dsid": account.dsPersonId,
            "udid": udid,
            "storeCookies": cookies,
            "headers": headers
        ]
        return try JSONSerialization.data(withJSONObject: context)
    }

    func submitCode(_ code: String) {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        requiresCode = false
        transport.logStage("2FA code submitted")
        if let relay = codeRelay {
            Task { await relay.submit(code) }
            return
        }
        codeContinuation?.resume(returning: code)
        codeContinuation = nil
    }

    func cancelCode() {
        cancelPendingCode()
    }

    private func requestCode() async throws -> String {
        transport.logStage("2FA code requested")
        return try await withCheckedThrowingContinuation { continuation in
            codeContinuation = continuation
            requiresCode = true
        }
    }

    private func cancelPendingCode() {
        requiresCode = false
        if let relay = codeRelay {
            Task { await relay.cancel() }
            codeRelay = nil
        }
        codeContinuation?.resume(throwing: CancellationError())
        codeContinuation = nil
    }

    private func randomHardware20() -> Data {
        var bytes = [UInt8](repeating: 0, count: 20)
        bytes.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = SecRandomCopyBytes(kSecRandomDefault, buffer.count, base)
        }
        return Data(bytes)
    }

    private var macTestFlightHeaders: [String: String] {
        [
            "User-Agent": "TestFlight/4.4.0 (Macintosh; macOS 27.2)",
            "X-Apple-Device-Model": "Mac17,8",
            "X-Apple-TA-Device": "Mac17,8",
            "X-Apple-TestFlight-iOS": "0",
            "X-Apple-Rosetta-Available": "0"
        ]
    }

    func refreshCatalog() async {
        catalogGeneration += 1
        let generation = catalogGeneration
        isLoading = true
        defer { isLoading = false }
        do {
            transport.logStage("Catalog request")
            if tfSession != nil {
                let result = try await withSessionRetry {
                    guard let current = self.tfSession else { throw TFError.noAccount }
                    return try await TFAPI.catalogConditional(session: current, etag: self.catalogETag, log: { line in
                        self.transport.logStage(line)
                    })
                }
                if result.notModified {
                    transport.logStage("Catalog 304 not modified")
                    return
                }
                if let etag = result.etag { catalogETag = etag }
                let betaApps = result.apps
                var existingIcons: [String: URL] = [:]
                var existingApps: [String: TestFlightApp] = [:]
                for current in self.apps {
                    if let icon = current.iconURL { existingIcons[current.id] = icon }
                    existingApps[current.id] = current
                }
                let mapped = betaApps.map { app -> TestFlightApp in
                    var mappedApp = TestFlightApp(bundle: app.bundleID, name: app.name, appID: app.id,
                                  version: app.latestVersion,
                                  iconURL: TFIcon.cached(appID: app.id) ?? existingIcons[app.id],
                                  developerName: app.developerName,
                                  buildCount: app.buildCount > 0 ? app.buildCount : nil)
                    if let old = existingApps[app.id] {
                        mappedApp.detail = old.detail
                        mappedApp.availability = old.availability
                        mappedApp.incompatiblePlatforms = old.incompatiblePlatforms
                        mappedApp.iconColors = old.iconColors
                        if (mappedApp.developerName ?? "").isEmpty, let dev = old.developerName, !dev.isEmpty {
                            mappedApp.developerName = dev
                        }
                    }
                    return mappedApp
                }
                guard generation == self.catalogGeneration else { return }
                apps = mapped
                saveStoredSession()
                Task { await self.preloadIcons() }
                let filtered = await filteredApps(mapped, forceNetwork: true)
                guard generation == self.catalogGeneration else { return }
                if !filtered.isEmpty { apps = filtered }
                Task { await self.preloadIcons() }
                transport.logStage("TestFlight catalog: \(apps.count)/\(mapped.count) apps")
                saveStoredSession()
                return
            }
            let data: Data
            if let swiftSession {
                data = try await swiftSession.catalog(transport: transport)
            } else if let client {
                data = try await client.catalog()
            } else {
                return
            }
            transport.logStage("Catalog success \(data.count) bytes")
            var existingIcons: [String: URL] = [:]
            for current in apps {
                if let icon = current.iconURL { existingIcons[current.id] = icon }
            }
            guard generation == self.catalogGeneration else { return }
            apps = parseCatalog(data).map { app in
                var copy = app
                if copy.iconURL == nil {
                    copy.iconURL = existingIcons[copy.id] ?? TFIcon.cached(appID: copy.appID ?? "")
                }
                return copy
            }
            Task { await self.preloadIcons() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadBuilds(for app: TestFlightApp) async {
        guard let appID = app.appID, tfSession != nil else {
            buildError = "testflight_login_required".localized
            return
        }
        buildsGeneration += 1
        let generation = buildsGeneration
        builds = filterIOSBuilds(pruneRedundantSparse(mergeBuildLists(savedBuilds(appID: appID) + downloadedBuilds(bundle: app.bundle))))
        trainGroups = normalizeTrainGroups(savedTrainGroups(appID: appID)).filter { $0.platformList.contains("ios") }
        buildError = nil
        buildsBundle = app.bundle
        isLoadingBuilds = true
        defer {
            if generation == buildsGeneration { isLoadingBuilds = false }
        }
        guard tfSession != nil else { return }
        do {
            let groups = try await withSessionRetry {
                guard let current = self.tfSession else { throw TFError.noAccount }
                return try await TFAPI.trainGroups(appID: appID, session: current) { line in
                    TFLog.append(line)
                }
            }
            let merged = self.mergeTrainGroups(groups, appID: appID)
            guard generation == self.buildsGeneration else { return }
            if merged.isEmpty {
                self.transport.logStage("train groups empty for \(appID), cached=\(self.trainGroups.count) builds=\(self.builds.count)")
                if self.trainGroups.isEmpty && self.builds.isEmpty {
                    self.buildError = "testflight_no_builds".localized
                }
            } else {
                self.trainGroups = merged
            }
        } catch {
            self.transport.logStage("train groups unavailable for \(appID): \(error.localizedDescription)")
            guard generation == self.buildsGeneration else { return }
            if self.trainGroups.isEmpty, self.builds.isEmpty {
                self.buildError = error.localizedDescription
            }
        }
    }

    func loadBuildsForGroup(_ group: TFTrainGroup, app: TestFlightApp) async {
        guard let appID = app.appID, tfSession != nil else { return }
        let generation = buildsGeneration
        let version = group.version
        prefetchInstallMetadataForLatestBuild(appID: appID, version: version)
        let platforms = ["ios"]
        let results: [(Bool, [TFBuild])]
        do {
            results = try await withSessionRetry {
                guard let current = self.tfSession else { throw TFError.noAccount }
                return try await withThrowingTaskGroup(of: (Bool, [TFBuild]).self) { tg in
                    for platform in platforms {
                        tg.addTask { [transport = self.transport] in
                            do {
                                let list = try await TFAPI.buildsForTrain(appID: appID, platform: platform,
                                                                          version: version, session: current) { line in
                                    TFLog.append(line)
                                }
                                return (true, list)
                            } catch let error as TFError {
                                if case let .http(status, _, _) = error, status == 404 || status == 410 {
                                    return (true, [])
                                }
                                if case let .http(status, _, _) = error, status == 401 || status == 403 {
                                    throw error
                                }
                                transport.logStage("builds for \(platform)/\(version) failed: \(error.localizedDescription)")
                                return (false, [])
                            } catch {
                                transport.logStage("builds for \(platform)/\(version) failed: \(error.localizedDescription)")
                                return (false, [])
                            }
                        }
                    }
                    var out: [(Bool, [TFBuild])] = []
                    for try await item in tg { out.append(item) }
                    return out
                }
            }
        } catch {
            guard generation == buildsGeneration else { return }
            groupLoadFailures.insert(group.id)
            return
        }
        let fetched = results.flatMap { $0.1 }
        if fetched.isEmpty {
            // Trusted empty (e.g. 404/410) is a legitimate "no builds"; anything else is a
            // load failure the expanded card must surface instead of spinning forever.
            if results.allSatisfy(\.0) {
                groupLoadFailures.remove(group.id)
            } else {
                groupLoadFailures.insert(group.id)
            }
            return
        }
        groupLoadFailures.remove(group.id)
        let trusted = results.allSatisfy(\.0)
        let fetchedIDs = Set(fetched.map(\.id))
        let downloaded = downloadedBuilds(bundle: app.bundle)
        let downloadedIDs = Set(downloaded.map(\.id))
        func isPhantom(_ build: TFBuild) -> Bool {
            !fetchedIDs.contains(build.id) && build.shortVersion == version
                && build.buildVersion.isEmpty && build.fileSizeBytes == nil
                && build.expirationISO == nil && build.releaseDateISO == nil
        }

        var history = mergeBuildLists(savedBuilds(appID: appID) + fetched)
        if trusted {
            history = history.filter { !isPhantom($0) }
            if !history.isEmpty, let data = try? JSONEncoder().encode(history) {
                try? data.write(to: buildHistoryURL(appID: appID), options: .atomic)
            }
        }
        var combined = history
        combined.append(contentsOf: downloaded)
        var display = filterIOSBuilds(pruneRedundantSparse(mergeBuildLists(combined)))
        if trusted {
            display = display
                .filter { !isPhantom($0) }
                .map { build in
                    (!fetchedIDs.contains(build.id) && !downloadedIDs.contains(build.id)
                        && build.shortVersion == version) ? build.markingExpired() : build
                }
        }
        guard generation == buildsGeneration else { return }
        await MainActor.run {
            self.builds = display
        }
        prefetchInstallMetadataForLatestBuild(appID: appID, version: version)
    }

    func downloadedBuildIDs(bundle: String) -> Set<String> {
        Set(downloadedBuilds(bundle: bundle).map(\.id))
    }

    private func downloadedBuilds(bundle: String) -> [TFBuild] {
        guard !bundle.isEmpty else { return [] }
        let folder = outputDirectory.appendingPathComponent(bundle, isDirectory: true)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var result: [TFBuild] = []
        for item in items {
            let product = item.appendingPathComponent("product.json")
            guard let data = try? Data(contentsOf: product),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let buildID = json["buildId"] as? String, !buildID.isEmpty else { continue }
            let parsed = Self.parseProductVersion(json["version"] as? String ?? "")
            let shortVersion = (json["shortVersion"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? parsed.short
            let buildVersion = (json["buildVersion"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? parsed.build
            result.append(TFBuild(
                id: buildID,
                shortVersion: shortVersion,
                buildVersion: buildVersion,
                platform: (json["platform"] as? String) ?? "ios",
                expirationISO: nil,
                releaseDateISO: json["downloadedAt"] as? String,
                fileSizeBytes: (json["bytes"] as? NSNumber)?.int64Value,
                whatsNew: nil,
                expired: false
            ))
        }
        return result
    }

    func loadIcon(for app: TestFlightApp) async {
        guard let index = apps.firstIndex(where: { $0.id == app.id }),
              apps[index].iconURL == nil,
              !loadingIcons.contains(app.id) else { return }
        let appID = app.appID ?? ""
        guard !appID.isEmpty || !app.bundle.isEmpty else { return }
        loadingIcons.insert(app.id)
        defer { loadingIcons.remove(app.id) }

        let log: @Sendable (String) -> Void = { [weak self] line in
            self?.transport.logStage(line)
        }
        var asset: TFIconAsset?
        if !appID.isEmpty, let session = tfSession {
            asset = await TFAPI.iconAsset(appID: appID, session: session, log: log)
        }
        if asset == nil, !appID.isEmpty {
            asset = await TFIcon.publicArtworkAsset(appID: appID, log: log)
        }
        if asset == nil, !app.bundle.isEmpty {
            asset = await Self.publicArtwork(bundleID: app.bundle, log: log)
        }
        guard let asset else { return }
        let cached: URL? = appID.isEmpty
            ? nil
            : await TFIcon.cache(appID: appID, asset: asset, log: log)
        let url = cached ?? asset.urlTemplate.flatMap { TFIcon.url(from: $0, side: 128) }
        guard let url else { return }
        if !appID.isEmpty { TFIcon.remember(appID: appID, url: url) }
        AppImagePipeline.prefetch([
            AppImagePipeline.request(url: url, pointSize: CGSize(width: 64, height: 64), contentMode: .fill)
        ])
        if let current = apps.firstIndex(where: { $0.id == app.id }) {
            apps[current].iconURL = url
            if apps[current].iconColors == nil {
                apps[current].iconColors = asset.colors
            }
            if !appID.isEmpty { saveStoredSession() }
        }
    }

    func loadDetail(for app: TestFlightApp) async -> TFAppDetail? {
        if let existing = apps.first(where: { $0.id == app.id })?.detail { return existing }
        guard let session = tfSession, let appID = app.appID, !appID.isEmpty,
              !loadingDetails.contains(app.id) else { return nil }
        loadingDetails.insert(app.id)
        defer { loadingDetails.remove(app.id) }

        let log: @Sendable (String) -> Void = { [weak self] line in
            self?.transport.logStage(line)
        }
        let detail = await TFAPI.appDetailV3(appID: appID,
                                             fallbackName: app.name,
                                             fallbackDeveloper: app.developerName,
                                             isPhone: true,
                                             session: session, log: log)
        guard let detail else { return nil }
        if let index = apps.firstIndex(where: { $0.id == app.id }) {
            apps[index].apply(detail: detail)
            saveStoredSession()
        }
        return detail
    }

    private func preloadIcons(retry: Bool = true) async {
        let cachedRequests = apps.compactMap { app -> ImageRequest? in
            guard let url = app.iconURL else { return nil }
            return AppImagePipeline.request(url: url, pointSize: CGSize(width: 64, height: 64), contentMode: .fill)
        }
        AppImagePipeline.prefetch(cachedRequests)

        let missing = apps.filter {
            $0.iconURL == nil && (!($0.appID ?? "").isEmpty || !$0.bundle.isEmpty)
        }
        guard !missing.isEmpty else { return }
        let transport = self.transport
        let region = metadataRegion
        let log: @Sendable (String) -> Void = { line in transport.logStage(line) }

        if let session = tfSession {
            let batchIDs = missing.compactMap { $0.appID }.filter { !$0.isEmpty }
            if !batchIDs.isEmpty {
                let details = (try? await TFAPI.appDetailsBatch(appIDs: batchIDs, session: session, log: log)) ?? [:]
                if !details.isEmpty {
                    var prefetch: [ImageRequest] = []
                    for (appID, detail) in details {
                        guard let index = apps.firstIndex(where: { $0.appID == appID }) else { continue }
                        apps[index].apply(detail: detail)
                        let targetID = apps[index].id
                        guard let asset = detail.iconAsset,
                              let url = asset.urlTemplate.flatMap({ TFIcon.url(from: $0, side: 128) }) else { continue }
                        let cached = await TFIcon.cache(appID: appID, asset: asset, log: log)
                        let final = cached ?? url
                        if let idx = apps.firstIndex(where: { $0.id == targetID }),
                           apps[idx].iconURL == nil || cached != nil {
                            apps[idx].iconURL = final
                        }
                        TFIcon.remember(appID: appID, url: final)
                        prefetch.append(AppImagePipeline.request(url: final,
                                                                 pointSize: CGSize(width: 64, height: 64),
                                                                 contentMode: .fill))
                    }
                    AppImagePipeline.prefetch(prefetch)
                    saveStoredSession()
                    transport.logStage("batch details: \(details.count)/\(batchIDs.count) apps")
                }
            }
        }
        let stillMissing = apps.filter {
            $0.iconURL == nil && (!($0.appID ?? "").isEmpty || !$0.bundle.isEmpty)
        }
        var pending = stillMissing
        var attempt = 0
        let batchSize = 16
        while attempt < 3 && !pending.isEmpty {
            var resolved: [(id: String, url: URL)] = []
            var offset = 0
            while offset < pending.count {
                let end = min(offset + batchSize, pending.count)
                let batch = Array(pending[offset..<end])
                let results: [(String, URL)] = await withTaskGroup(of: (String, URL)?.self) { group in
                    let session = self.tfSession
                    for app in batch {
                        let appIDValue = app.appID ?? ""
                        let bundle = app.bundle
                        let id = app.id
                        group.addTask {
                            if !appIDValue.isEmpty, let session,
                               let asset = await TFAPI.iconAsset(appID: appIDValue, session: session, log: log),
                               let url = asset.urlTemplate.flatMap({ TFIcon.url(from: $0, side: 128) }) {
                                let cached = await TFIcon.cache(appID: appIDValue, asset: asset, log: log)
                                return (id, cached ?? url)
                            }
                            if !appIDValue.isEmpty,
                               let asset = await TFIcon.publicArtworkAsset(appID: appIDValue, country: region, log: log),
                               let url = asset.urlTemplate.flatMap({ TFIcon.url(from: $0, side: 128) }) {
                                let cached = await TFIcon.cache(appID: appIDValue, asset: asset, log: log)
                                return (id, cached ?? url)
                            }
                            if !bundle.isEmpty,
                               let asset = await Self.publicArtwork(bundleID: bundle, log: log),
                               let url = asset.urlTemplate.flatMap({ TFIcon.url(from: $0, side: 128) }) {
                                return (id, url)
                            }
                            return nil
                        }
                    }
                    var collected: [(String, URL)] = []
                    for await entry in group {
                        if let entry { collected.append(entry) }
                    }
                    return collected
                }
                resolved.append(contentsOf: results)
                offset = end
            }

            var prefetch: [ImageRequest] = []
            for (id, url) in resolved {
                if let current = apps.firstIndex(where: { $0.id == id }), apps[current].iconURL == nil {
                    apps[current].iconURL = url
                }
                prefetch.append(AppImagePipeline.request(url: url,
                                                         pointSize: CGSize(width: 64, height: 64),
                                                         contentMode: .fill))
                if let appID = apps.first(where: { $0.id == id })?.appID, !appID.isEmpty {
                    TFIcon.remember(appID: appID, url: url)
                }
            }
            AppImagePipeline.prefetch(prefetch)
            saveStoredSession()

            pending = apps.filter {
                $0.iconURL == nil && (!($0.appID ?? "").isEmpty || !$0.bundle.isEmpty)
            }
            attempt += 1
            if !pending.isEmpty && attempt < 3 {
                try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
            }
        }
    }

    func startDownloadFromUI(app: TestFlightApp, buildID: String? = nil) {
        SoundEffects.play(.charge)
        let version = buildID.flatMap { id in builds.first(where: { $0.id == id })?.versionSummary } ?? app.version
        transport.logStage("UI download button tapped app=\(app.appID ?? "-") bundled=\(app.bundle) build=\(buildID ?? "latest") version=\(version ?? "-")")
        Task { await download(app: app, buildID: buildID, versionLabel: version) }
    }

    func download(app: TestFlightApp, buildID: String? = nil, versionLabel: String? = nil) async {
        guard let appID = app.appID, tfSession != nil else {
            error = "testflight_login_required".localized
            return
        }
        var bundle = app.bundle
        if bundle.isEmpty {
            transport.logStage("resolve bundle for app \(appID)")
            bundle = (try? await withSessionRetry {
                guard let current = self.tfSession else { throw TFError.noAccount }
                return try await TFAPI.resolveBundle(appID: appID, session: current) { line in
                    self.transport.logStage(line)
                }
            }) ?? ""
            if bundle.isEmpty {
                bundle = (try? await TFAPI.publicBundleID(appID: appID) { [weak self] line in
                    self?.transport.logStage(line)
                }) ?? ""
            }
            if !bundle.isEmpty, let index = apps.firstIndex(where: { $0.id == app.id }) {
                apps[index].bundle = bundle
                saveStoredSession()
                transport.logStage("resolved bundle \(bundle) for \(appID)")
            }
        }
        guard !bundle.isEmpty else {
            error = "testflight_bundle_missing".localized
            SoundEffects.play(.error)
            transport.logStage("bundle resolve failed for app \(appID)")
            return
        }
        await download(bundle: bundle, buildID: buildID, versionLabel: versionLabel)
    }

    func startDownloadFromUI(bundle: String, buildID: String? = nil) {
        transport.logStage("UI download button tapped bundle=\(bundle) build=\(buildID ?? "latest")")
        Task { await download(bundle: bundle, buildID: buildID) }
    }

    func pauseUnifiedDownload(taskID: UUID) {
        transferHandles[taskID]?.pause()
    }

    func resumeUnifiedDownload(taskID: UUID, bundle: String) {
        if let handle = transferHandles[taskID] {
            handle.resume()
            return
        }

        Task { await download(bundle: bundle, unifiedTaskID: taskID) }
    }

    func cancelUnifiedDownload(taskID: UUID) {
        transferHandles[taskID]?.cancel()
    }

    private func failUnifiedTask(_ taskID: UUID, message: String) {
        if let task = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == taskID }) {
            task.runtime.transition(to: .failed)
            task.runtime.activeConnections = 0
            task.runtime.error = message
        }
        UnifiedDownloadManager.shared.saveDownloadTasks()
        UnifiedDownloadManager.shared.failTestFlightTask(taskID: taskID)
    }

    func ensureSinf(ipaPath: String, appID: String, buildID: String? = nil) async -> Bool? {
        let url = URL(fileURLWithPath: ipaPath)
        let members = TFSINF.members(ipa: url)
        if members.contains(where: { $0.contains("/SC_Info/") && $0.hasSuffix(".sinf") }) {
            return true
        }
        guard let context = tfContext, let session = tfSession,
              !appID.isEmpty, UInt64(appID) != nil else { return nil }
        var resolvedBuild = buildID ?? ""
        if resolvedBuild.isEmpty,
           let data = try? Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent("product.json")),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let value = json["buildId"] as? String {
            resolvedBuild = value
        }
        guard !resolvedBuild.isEmpty, resolvedBuild != "unknown" else { return nil }
        let log: @Sendable (String) -> Void = { [weak self] line in
            self?.transport.logStage(line)
        }
        do {
            let metadata = try await TFAPI.installMetadata(
                appID: appID, buildID: resolvedBuild, session: session,
                headers: storeHeaders(for: context), dsid: context.dsid,
                hardware20: context.hardware20, storefront: storeFront(for: context),
                log: log
            )
            let report = try TFSINF.install(metadata: metadata, ipa: url)
            transport.logStage("sinf repair: added \(report.addedCount) for \(url.lastPathComponent)")
            return report.addedCount > 0 ? true : nil
        } catch {
            transport.logStage("sinf repair failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func installMetadataKey(appID: String, buildID: String) -> String? {
        guard let context = tfContext, let session = tfSession else { return nil }
        let account = session.account.isEmpty ? session.dsid : session.account
        return account + "|" + context.storefront + "|" + appID + "|" + buildID
    }

    private func storeInstallMetadata(_ data: Data, forKey key: String) {
        if installMetadataCache.count >= 32 { installMetadataCache.removeAll() }
        installMetadataCache[key] = InstallMetadataEntry(data: data, fetchedAt: Date())
    }

    private func requestInstallMetadata(appID: String, buildID: String,
                                        log: @escaping @Sendable (String) -> Void) async throws -> Data {
        try await withSessionRetry {
            guard let context = self.tfContext, let current = self.tfSession else { throw TFError.noAccount }
            return try await TFAPI.installMetadata(
                appID: appID, buildID: buildID, session: current,
                headers: self.storeHeaders(for: context), dsid: context.dsid,
                hardware20: context.hardware20, storefront: self.storeFront(for: context),
                log: log
            )
        }
    }

    private func installMetadata(appID: String, buildID: String,
                                 log: @escaping @Sendable (String) -> Void) async throws -> Data {
        let key = installMetadataKey(appID: appID, buildID: buildID)
        if let key, let entry = installMetadataCache[key],
           Date().timeIntervalSince(entry.fetchedAt) < Self.installMetadataTTL {
            transport.logStage("install: reuse prefetched metadata build \(buildID) \(entry.data.count) B")
            return entry.data
        }
        if let key, let running = installMetadataTasks[key], let data = try? await running.value {
            return data
        }
        let data = try await requestInstallMetadata(appID: appID, buildID: buildID, log: log)
        if let key { storeInstallMetadata(data, forKey: key) }
        return data
    }

    func prefetchInstallMetadata(appID: String, buildID: String) {
        guard let key = installMetadataKey(appID: appID, buildID: buildID) else { return }
        if let entry = installMetadataCache[key],
           Date().timeIntervalSince(entry.fetchedAt) < Self.installMetadataTTL { return }
        guard installMetadataTasks[key] == nil else { return }
        let log: @Sendable (String) -> Void = { [weak self] line in
            self?.transport.logStage(line)
        }
        installMetadataTasks[key] = Task { @MainActor [weak self] in
            guard let self else { throw TFError.noAccount }
            defer { self.installMetadataTasks[key] = nil }
            let data = try await self.requestInstallMetadata(appID: appID, buildID: buildID, log: log)
            self.storeInstallMetadata(data, forKey: key)
            self.transport.logStage("install: prefetched metadata build \(buildID) \(data.count) B")
            return data
        }
    }

    private func prefetchInstallMetadataForLatestBuild(appID: String, version: String) {
        let candidates = builds.filter {
            !$0.isExpired && $0.shortVersion == version && $0.platform.lowercased().contains("ios")
        }
        guard let latest = candidates.max(by: { (Int($0.id) ?? 0) < (Int($1.id) ?? 0) }),
              Int(latest.id) != nil else { return }
        prefetchInstallMetadata(appID: appID, buildID: latest.id)
    }

    func download(bundle rawBundle: String, buildID requestedBuildID: String? = nil, versionLabel: String? = nil, unifiedTaskID existingTaskID: UUID? = nil) async {
        let bundle = rawBundle.trimmingCharacters(in: .whitespacesAndNewlines)
        transport.logStage("download call bundle=\(bundle) build=\(requestedBuildID ?? "latest") tfContext=\(tfContext != nil) tfSession=\(tfSession != nil)")
        guard !bundle.isEmpty else {
            error = "testflight_bundle_missing".localized
            if let existingTaskID { failUnifiedTask(existingTaskID, message: "testflight_bundle_missing".localized) }
            return
        }

        guard !activeDownloadBundles.contains(bundle) else {
            transport.logStage("download ignored, transfer already running bundle=\(bundle)")
            if let existingTaskID { failUnifiedTask(existingTaskID, message: "testflight_download_unavailable".localized) }
            return
        }
        transport.logStage("download tap bundle=\(bundle) build=\(requestedBuildID ?? "latest") tfContext=\(tfContext != nil) tfSession=\(tfSession != nil) swiftSession=\(swiftSession != nil) client=\(client != nil)")
        guard tfContext != nil || tfSession != nil || swiftSession != nil || client != nil else {
            error = "testflight_login_required".localized
            if let existingTaskID { failUnifiedTask(existingTaskID, message: "testflight_login_required".localized) }
            return
        }

        let effectiveRequestedBuildID = requestedBuildID ?? lastBuildIDByBundle[bundle]

        if let context = tfContext, let session = tfSession {
            guard let app = apps.first(where: { $0.bundle == bundle }), let appID = app.appID else {
                error = "testflight_download_unavailable".localized
                if let existingTaskID { failUnifiedTask(existingTaskID, message: "testflight_download_unavailable".localized) }
                return
            }
            activeDownloadBundles.insert(bundle)
            defer { activeDownloadBundles.remove(bundle) }
            downloadingBundle = bundle
            downloadingBuildID = effectiveRequestedBuildID
            lastOutput = nil
            status = nil
            downloadProgress = 0
            showsErrorAlert = false
            let storedIconURL = apps.first(where: { $0.id == app.id })?.iconURL ?? app.iconURL
            let resolvedIconURL = TFIcon.resolvedURL(storedURL: storedIconURL, appID: appID)
            let iconURLString = resolvedIconURL?.absoluteString
            if let iconIndex = apps.firstIndex(where: { $0.id == app.id }),
               apps[iconIndex].iconURL != resolvedIconURL {
                apps[iconIndex].iconURL = resolvedIconURL
                saveStoredSession()
            }
            var resolvedVersion = versionLabel ?? app.version ?? ""
            if resolvedVersion.isEmpty, let appID = app.appID {
                let detail = await TFAPI.appDetailV3(appID: appID, session: session) { [weak self] line in
                    self?.transport.logStage(line)
                }
                if let detail = detail, !detail.versionSummary.isEmpty {
                    resolvedVersion = detail.versionSummary
                    if let index = apps.firstIndex(where: { $0.id == app.id }) {
                        apps[index].version = resolvedVersion
                        saveStoredSession()
                    }
                }
            }

            let unifiedTaskID = existingTaskID ?? UnifiedDownloadManager.shared.addDownload(
                bundleIdentifier: bundle,
                name: app.name,
                version: resolvedVersion,
                identifier: Int(appID) ?? 0,
                iconURL: iconURLString,
                isTestFlight: true,
                recreateIfFinished: true
            )
            let transferHandle = TFTransferHandle()
            transferHandles[unifiedTaskID] = transferHandle
            defer {
                if transferHandles[unifiedTaskID] === transferHandle {
                    transferHandles[unifiedTaskID] = nil
                }
            }
            var unifiedMaxConnections: Int?
            if let task = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == unifiedTaskID }) {
                task.runtime.transition(to: .downloading)
                task.runtime.error = nil
                task.runtime.beginTask(resumeBytes: task.runtime.completedBytes)
                unifiedMaxConnections = task.maxConnections
            }
            UnifiedDownloadManager.shared.saveDownloadTasks()
            UnifiedDownloadManager.shared.beginTestFlightTask(taskID: unifiedTaskID)
            if resolvedIconURL == nil {
                Task { await self.loadIcon(for: app) }
            }
            defer {
                downloadingBundle = nil
                downloadingBuildID = nil
            }
            do {
                let log: @Sendable (String) -> Void = { [weak self] line in
                    self?.transport.logStage(line)
                }
                let buildID: String
                if let effectiveRequestedBuildID, !effectiveRequestedBuildID.isEmpty {
                    buildID = effectiveRequestedBuildID
                    downloadingBuildID = effectiveRequestedBuildID
                } else {
                    buildID = try await withSessionRetry {
                        guard let current = self.tfSession else { throw TFError.noAccount }
                        return try await TFAPI.buildID(appID: appID, platform: "ios",
                                                       session: current, log: log)
                    }
                    downloadingBuildID = buildID
                }
                lastBuildIDByBundle[bundle] = buildID
                let metadataKey = installMetadataKey(appID: appID, buildID: buildID)
                let metadata = try await installMetadata(appID: appID, buildID: buildID, log: log)
                let envelope = try TFDownload.envelope(
                    dsid: context.dsid, headers: storeHeaders(for: context),
                    storeCookies: context.storeCookies,
                    udid: context.hardware20.map { String(format: "%02x", $0) }.joined()
                )
                let progressGate = ProgressGate()
                let connectionGate = ProgressGate()
                let report = try await TFDownload.run(
                    bundle: bundle,
                    context: envelope,
                    hardware20: context.hardware20,
                    identity: storeHeaders(for: context),
                    metadata: metadata,
                    buildID: buildID,
                    versionLabel: versionLabel ?? app.version,
                    platform: "ios",
                    handle: transferHandle,
                    maxConnections: unifiedMaxConnections,
                    progress: { [weak self] done, total in
                        guard total > 0 else { return }
                        guard progressGate.allow(final: done >= total) else { return }
                        Task { @MainActor in
                            self?.downloadProgress = Double(done) / Double(total)
                            if let task = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == unifiedTaskID }),
                               task.runtime.status == .downloading {
                                task.runtime.updateProgress(completed: done, total: total)
                            }
                        }
                    },
                    onActiveConnections: { connections in
                        guard connectionGate.allow() else { return }
                        Task { @MainActor in
                            if let task = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == unifiedTaskID }),
                               task.runtime.status == .downloading {
                                task.runtime.activeConnections = connections
                            }
                        }
                    },
                    stage: { [weak self] stage in
                        guard stage != "downloading" else { return }
                        Task { @MainActor [weak self] in
                            self?.downloadProgress = min(self?.downloadProgress ?? 0, 0.99)
                            if let task = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == unifiedTaskID }) {
                                task.runtime.speed = "download_processing".localized
                            }
                        }
                    },
                    refresh: { [weak self] in
                        let renewed: Data? = try? await self?.requestInstallMetadata(
                            appID: appID, buildID: buildID, log: log
                        )
                        if let renewed, let metadataKey {
                            await self?.storeInstallMetadata(renewed, forKey: metadataKey)
                        }
                        return renewed
                    },
                    log: log
                )
                lastOutput = report.output
                SoundEffects.play(.chime)
                if let task = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == unifiedTaskID }) {
                    if task.runtime.status == .cancelled {

                        UnifiedDownloadManager.shared.cancelTestFlightTask(taskID: unifiedTaskID)
                        return
                    }
                    task.runtime.markCompleted(fileSize: Int64(report.outputBytes))
                    task.runtime.transition(to: .completed)
                    task.runtime.activeConnections = 0
                    task.localFilePath = report.output.path
                    task.runtime.error = nil
                }
                UnifiedDownloadManager.shared.completedRequests.insert(unifiedTaskID)
                UnifiedDownloadManager.shared.saveDownloadTasks()
                UnifiedDownloadManager.shared.finishTestFlightTask(taskID: unifiedTaskID)
                let megabytes = Double(report.outputBytes) / 1_048_576.0
                status = String(format: "testflight_downloaded_format".localized,
                                report.output.lastPathComponent, megabytes)
            } catch {
                if let tfError = error as? TFError, case .cancelled = tfError {
                    UnifiedDownloadManager.shared.failTestFlightTask(taskID: unifiedTaskID)
                    return
                }
                let detail = error.localizedDescription
                let isUnavailable: Bool
                if let tfError = error as? TFError {
                    switch tfError {
                    case .appUnavailable:
                        isUnavailable = true
                    case let .http(status, _, _) where status == 404 || status == 410:
                        isUnavailable = true
                    default:
                        isUnavailable = false
                    }
                } else {
                    isUnavailable = detail.contains("404") || detail.contains("410")
                }
                let friendly = isUnavailable
                    ? String(format: "testflight_no_build".localized, app.name)
                    : detail
                self.error = friendly
                self.showsErrorAlert = false
                SoundEffects.play(.error)
                if let task = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == unifiedTaskID }) {
                    task.runtime.transition(to: .failed)
                    task.runtime.activeConnections = 0
                    task.runtime.error = friendly
                }
                UnifiedDownloadManager.shared.saveDownloadTasks()
                UnifiedDownloadManager.shared.failTestFlightTask(taskID: unifiedTaskID)
            }
            return
        }

        if swiftSession != nil {
            error = "testflight_download_unavailable".localized
            if let existingTaskID { failUnifiedTask(existingTaskID, message: "testflight_download_unavailable".localized) }
            return
        }
        guard let client else {
            error = "testflight_login_required".localized
            if let existingTaskID { failUnifiedTask(existingTaskID, message: "testflight_login_required".localized) }
            return
        }
        downloadingBundle = bundle
        lastOutput = nil
        status = nil
        defer { downloadingBundle = nil }
        do {
            let fileManager = FileManager.default
            try fileManager.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            let stamp = Int(Date().timeIntervalSince1970)
            let output = outputDirectory.appendingPathComponent("\(bundle)-\(stamp).ipa")
            transport.logStage("Download start \(bundle)")
            let result = try await client.download(bundle: bundle, to: output)
            transport.logStage("Download success \(bundle)")
            lastOutput = output
            let megabytes = Double(result.downloadedBytes) / 1_048_576.0
            status = String(format: "testflight_downloaded_format".localized, output.lastPathComponent, megabytes)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func switchAccount(email: String, saveCurrent: Bool = true) async {
        let target = email.lowercased()
        guard target != accountEmail?.lowercased() else { return }
        if saveCurrent { saveStoredSession() }
        guard let data = try? Data(contentsOf: accountSnapshotURL(target)),
              let stored = try? JSONDecoder().decode(StoredTestFlightSession.self, from: data) else { return }
        try? await client?.close()
        client = nil
        swiftSession = nil
        storeSession = nil
        device = nil
        apply(stored: stored)
        accountEmail = stored.email ?? target
        imported = true
        appleIDLoggedIn = true
        status = nil
        error = nil
        UserDefaults.standard.set(accountEmail, forKey: lastAccountKey)
        saveStoredSession()
        loadSavedAccountEmails()
        await refreshCatalog()
    }

    func beginAddAccount() async {
        saveStoredSession()
        try? await client?.close()
        client = nil
        swiftSession = nil
        tfContext = nil
        tfSession = nil
        device = nil
        storeSession = nil
        imported = false
        appleIDLoggedIn = false
        accountEmail = nil
        catalogGeneration += 1
        apps = []
        status = nil
        error = nil
        cancelPendingCode()
    }

    func logoutCurrentAccount() async {
        let current = accountEmail
        if let current, !current.isEmpty {
            try? FileManager.default.removeItem(at: accountSnapshotURL(current))
        }
        loadSavedAccountEmails()
        if let next = savedAccountEmails.first {
            accountEmail = nil
            await switchAccount(email: next, saveCurrent: false)
        } else {
            await clearSession()
        }
    }

    func deleteSavedAccount(email: String) async {
        if email.lowercased() == accountEmail?.lowercased() {
            await logoutCurrentAccount()
        } else {
            try? FileManager.default.removeItem(at: accountSnapshotURL(email))
            loadSavedAccountEmails()
        }
    }

    func cancelAddAccount() async -> Bool {
        guard !savedAccountEmails.isEmpty else { return false }
        let email = UserDefaults.standard.string(forKey: lastAccountKey) ?? savedAccountEmails[0]
        await switchAccount(email: email.lowercased(), saveCurrent: false)
        return imported
    }

    func clearSession() async {
        try? await client?.close()
        try? await device?.close()
        client = nil
        swiftSession = nil
        tfContext = nil
        tfSession = nil
        device = nil
        storeSession = nil
        imported = false
        appleIDLoggedIn = false
        accountEmail = nil
        isRestoringSession = false
        UserDefaults.standard.removeObject(forKey: lastAccountKey)
        settingsAccountEmail = nil
        settingsAutoAttempted = false
        catalogGeneration += 1
        apps = []
        lastOutput = nil
        status = nil
        cancelPendingCode()
        try? FileManager.default.removeItem(at: sessionFileURL)
        try? FileManager.default.removeItem(at: storedSessionURL)
        loadSavedAccountEmails()
    }

    private func restoreSession() async {
        loadSavedAccountEmails()
        if restoreStoredSession() {
            isRestoringSession = false
            if !ProcessInfo.processInfo.arguments.contains("-noCatalogRefresh") {
                await refreshCatalog()
            }
            return
        }
        if let email = UserDefaults.standard.string(forKey: lastAccountKey),
           savedAccountEmails.contains(email.lowercased()) {
            await switchAccount(email: email.lowercased(), saveCurrent: false)
            isRestoringSession = false
            return
        }
        guard let data = try? Data(contentsOf: sessionFileURL) else {
            isRestoringSession = false
            return
        }
        do {
            let client = try await makeClient(from: data)
            self.client = client
            imported = true
            await refreshCatalog()
        } catch {
            try? FileManager.default.removeItem(at: sessionFileURL)
        }
        isRestoringSession = false
    }

    private static func publicArtwork(bundleID: String, log: @escaping @Sendable (String) -> Void) async -> TFIconAsset? {
        for country in ["us", "cn", "hk", "jp", "tw"] {
            guard let encoded = bundleID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://itunes.apple.com/lookup?bundleId=\(encoded)&country=\(country)") else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = root["results"] as? [[String: Any]],
                  let first = results.first else { continue }
            let raw = (first["artworkUrl512"] as? String)
                ?? (first["artworkUrl100"] as? String)
                ?? (first["artworkUrl60"] as? String)
            if let raw, raw.contains("http") {
                log("icon: \(bundleID) 命中 App Store 图标 (\(country))")
                return TFIconAsset(urlTemplate: raw)
            }
        }
        return nil
    }

    private func buildHistoryURL(appID: String) -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("TestFlight/build-history", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(appID).json")
    }

    private func savedBuilds(appID: String) -> [TFBuild] {
        guard let data = try? Data(contentsOf: buildHistoryURL(appID: appID)),
              let list = try? JSONDecoder().decode([TFBuild].self, from: data) else { return [] }
        return list
    }

    private func trainGroupsURL(appID: String) -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("TestFlight/build-history", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(appID)-groups.json")
    }

    private func savedTrainGroups(appID: String) -> [TFTrainGroup] {
        guard let data = try? Data(contentsOf: trainGroupsURL(appID: appID)),
              let list = try? JSONDecoder().decode([TFTrainGroup].self, from: data) else { return [] }
        return list
    }

    private func normalizeTrainGroups(_ list: [TFTrainGroup]) -> [TFTrainGroup] {
        var map: [String: TFTrainGroup] = [:]
        for group in list {
            map[group.version] = map[group.version].map { $0.merging(group) } ?? group
        }
        return map.values.sorted { lhs, rhs in
            let lv = lhs.version.split(separator: ".").compactMap { Int($0) }
            let rv = rhs.version.split(separator: ".").compactMap { Int($0) }
            for (l, r) in zip(lv, rv) where l != r { return l > r }
            return lhs.id < rhs.id
        }
    }

    private func mergeTrainGroups(_ server: [TFTrainGroup], appID: String) -> [TFTrainGroup] {
        let merged = normalizeTrainGroups(server)
        if !merged.isEmpty, let data = try? JSONEncoder().encode(merged) {
            try? data.write(to: trainGroupsURL(appID: appID), options: .atomic)
        }
        return merged
    }

    private func mergeBuildLists(_ list: [TFBuild]) -> [TFBuild] {
        var map: [String: TFBuild] = [:]
        for build in list {
            if let existing = map[build.id] {
                map[build.id] = Self.richerBuild(existing, build)
            } else {
                map[build.id] = build
            }
        }
        return map.values.sorted {
            (Int64($0.id) ?? 0, $0.buildVersion) > (Int64($1.id) ?? 0, $1.buildVersion)
        }
    }

    static func parseProductVersion(_ raw: String) -> (short: String, build: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasSuffix(")"), let open = text.range(of: " (", options: .backwards) else {
            return (text, "")
        }
        let short = String(text[..<open.lowerBound])
        let build = String(text[open.upperBound..<text.index(before: text.endIndex)])
        return (short, build)
    }

    private static func richerBuild(_ a: TFBuild, _ b: TFBuild) -> TFBuild {
        func score(_ build: TFBuild) -> Int {
            var value = 0
            if !build.buildVersion.isEmpty { value += 1 }
            if build.fileSizeBytes != nil { value += 2 }
            if build.expirationISO != nil { value += 2 }
            if build.releaseDateISO != nil { value += 1 }
            if build.whatsNew != nil { value += 1 }
            return value
        }
        let primary = score(b) >= score(a) ? b : a
        let secondary = score(b) >= score(a) ? a : b
        return TFBuild(
            id: primary.id,
            shortVersion: primary.shortVersion.isEmpty ? secondary.shortVersion : primary.shortVersion,
            buildVersion: primary.buildVersion.isEmpty ? secondary.buildVersion : primary.buildVersion,
            platform: primary.platform,
            expirationISO: primary.expirationISO ?? secondary.expirationISO,
            releaseDateISO: primary.releaseDateISO ?? secondary.releaseDateISO,
            fileSizeBytes: primary.fileSizeBytes ?? secondary.fileSizeBytes,
            whatsNew: primary.whatsNew ?? secondary.whatsNew,
            expired: primary.expired && secondary.expired
        )
    }

    private func isSparseBuild(_ build: TFBuild) -> Bool {
        build.buildVersion.isEmpty && build.fileSizeBytes == nil
            && build.expirationISO == nil && build.releaseDateISO == nil
    }

    private func pruneRedundantSparse(_ builds: [TFBuild]) -> [TFBuild] {
        let richVersions = Set(builds.filter { !isSparseBuild($0) }.map(\.shortVersion))
        guard !richVersions.isEmpty else { return builds }
        return builds.filter { !isSparseBuild($0) || !richVersions.contains($0.shortVersion) }
    }

    private func filterIOSBuilds(_ builds: [TFBuild]) -> [TFBuild] {
        builds.filter { build in
            let platform = build.platform.lowercased()
            return platform.isEmpty || platform.contains("ios")
        }
    }

    func revalidateCatalog() async {
        guard imported, !isValidatingCatalog else { return }
        await filterUnavailableApps()
    }

    private func filterUnavailableApps() async {
        guard !isValidatingCatalog, tfSession != nil else { return }
        let hasMissingDetails = apps.contains { $0.appID != nil && $0.detail == nil }
        if sessionDetailRefreshed, let last = lastDetailSync, !hasMissingDetails,
           Date().timeIntervalSince(last) < Self.detailRefreshInterval {
            return
        }
        isValidatingCatalog = true
        defer { isValidatingCatalog = false }
        let generation = catalogGeneration
        let snapshot = apps
        let kept = await filteredApps(snapshot, forceNetwork: true)
        guard generation == catalogGeneration else { return }
        sessionDetailRefreshed = true
        transport.logStage("availability: kept \(kept.count)/\(apps.count) apps")
        if kept != apps {
            apps = kept
            saveStoredSession()
        }
    }

    private func filteredApps(_ list: [TestFlightApp], forceNetwork: Bool = false) async -> [TestFlightApp] {
        let allHaveDetail = list.allSatisfy { $0.appID == nil || $0.detail != nil }
        if !forceNetwork, allHaveDetail, let last = lastDetailSync,
           Date().timeIntervalSince(last) < Self.detailRefreshInterval {
            return Self.filterIOSOnly(list)
        }
        var seen = Set<String>()
        let catalog = list.compactMap { app -> TFBetaApp? in
            guard let appID = app.appID, !appID.isEmpty, seen.insert(appID).inserted else { return nil }
            return TFBetaApp(id: appID, name: app.name, bundleID: app.bundle,
                             latestVersion: app.version, buildCount: 0)
        }
        guard !catalog.isEmpty else { return list }
        let details = (try? await withSessionRetry {
            guard let current = self.tfSession else { throw TFError.noAccount }
            return try await TFAPI.allAppDetailsV3(for: catalog, session: current) { line in
                self.transport.logStage(line)
            }
        }) ?? [String: TFAppDetail]()
        guard !details.isEmpty else {
            transport.logStage("availability: bulk detail empty, keep all \(list.count)")
            return list
        }
        var enriched = list
        var enrichedCount = 0
        for index in enriched.indices {
            guard let appID = enriched[index].appID, let detail = details[appID] else { continue }
            enriched[index].apply(detail: detail)
            enrichedCount += 1
        }
        transport.logStage("availability: enriched \(enrichedCount)/\(enriched.count) apps")
        lastDetailSync = Date()
        let kept = Self.filterIOSOnly(enriched)
        transport.logStage("availability: \(kept.count)/\(enriched.count) apps have an iOS build")
        return kept
    }

    private static func filterIOSOnly(_ list: [TestFlightApp]) -> [TestFlightApp] {
        list.filter { app in
            guard let detail = app.detail else { return true }
            if let incompatible = detail.incompatiblePlatforms,
               incompatible.contains(where: { $0.lowercased().contains("ios") }) {
                return false
            }
            let builds = detail.platformBuilds ?? []
            let iosBuilds = builds.filter { $0.platform.lowercased().contains("ios") }
            guard !iosBuilds.isEmpty else { return false }
            return iosBuilds.contains { !$0.isExpired }
        }
    }

    private func normalizeIconURLs() {
        for index in apps.indices {
            guard let appID = apps[index].appID, !appID.isEmpty,
                  let iconURL = apps[index].iconURL, iconURL.isFileURL else { continue }
            if FileManager.default.fileExists(atPath: iconURL.path) { continue }
            apps[index].iconURL = TFIcon.cached(appID: appID)
        }
    }

    private func saveStoredSession() {
        guard let context = tfContext, let session = tfSession else { return }
        normalizeIconURLs()
        let stored = StoredTestFlightSession(
            body: context.body,
            hardware20: context.hardware20,
            storefront: context.storefront,
            headers: context.headers,
            dsid: context.dsid,
            storeCookies: context.storeCookies,
            sessionID: session.id,
            sessionDsid: session.dsid,
            account: session.account,
            baseHeaders: session.baseHeaders,
            email: accountEmail,
            apps: apps,
            detailSyncedAt: lastDetailSync
        )
        do {
            let directory = storedSessionURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.complete])
            let data = try JSONEncoder().encode(stored)
            try data.write(to: storedSessionURL, options: [.atomic, .completeFileProtection])
            if let email = accountEmail, !email.isEmpty {
                try? FileManager.default.createDirectory(at: accountsDirectory, withIntermediateDirectories: true)
                try? data.write(to: accountSnapshotURL(email), options: [.atomic, .completeFileProtection])
                if !savedAccountEmails.contains(email.lowercased()) {
                    loadSavedAccountEmails()
                }
            }
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var url = storedSessionURL
            try? url.setResourceValues(values)
        } catch {
            transport.logStage("TestFlight session save failed: \(error.localizedDescription)")
        }
    }

    private func restoreStoredSession() -> Bool {
        guard let data = try? Data(contentsOf: storedSessionURL),
              let stored = try? JSONDecoder().decode(StoredTestFlightSession.self, from: data) else {
            return false
        }
        apply(stored: stored)
        accountEmail = stored.email
        imported = true
        appleIDLoggedIn = true
        status = "testflight_session_imported".localized
        if let email = stored.email, !email.isEmpty {
            UserDefaults.standard.set(email, forKey: lastAccountKey)
            saveStoredSession()
        }
        loadSavedAccountEmails()
        transport.logStage("TestFlight session restored (\(apps.count) cached apps)")
        if apps.contains(where: { $0.iconURL == nil && $0.appID != nil }) {
            Task { await self.preloadIcons() }
        }
        if let front = effectiveStorefront, front != tfContext?.storefront {
            Task { await self.rebindRegionSession() }
        }
        return true
    }

    private func apply(stored: StoredTestFlightSession) {
        tfContext = TFContext(body: stored.body, hardware20: stored.hardware20,
                              storefront: stored.storefront, headers: stored.headers,
                              dsid: stored.dsid, storeCookies: stored.storeCookies)
        tfSession = TFSession(id: stored.sessionID, dsid: stored.sessionDsid,
                              account: stored.account, baseHeaders: stored.baseHeaders)
        catalogGeneration += 1
        apps = stored.apps
        lastDetailSync = stored.detailSyncedAt
        normalizeIconURLs()
    }

    private func makeClient(from data: Data) async throws -> TestFlightClient {
        do {
            return try await TestFlightClient(savedSession: data, transport: transport.transport)
        } catch {
            return try await TestFlightClient.fromStoreCookies(data, transport: transport.transport)
        }
    }

    private func persistSession(_ data: Data) throws {
        let fileManager = FileManager.default
        let directory = sessionFileURL.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        try data.write(to: sessionFileURL, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = sessionFileURL
        try? url.setResourceValues(values)
    }

    private func parseCatalog(_ data: Data) -> [TestFlightApp] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var found: [String: TestFlightApp] = [:]

        func stringValue(_ value: Any?) -> String? {
            if let string = value as? String, !string.isEmpty { return string }
            if let number = value as? NSNumber { return number.stringValue }
            return nil
        }

        func walk(_ value: Any) {
            if let dictionary = value as? [String: Any] {
                let bundle = stringValue(dictionary["bundleId"])
                    ?? stringValue(dictionary["bundleIdentifier"])
                    ?? stringValue(dictionary["bundleID"])
                    ?? stringValue(dictionary["bundle"])
                if let bundle, bundle.contains(".") {
                    let name = stringValue(dictionary["name"])
                        ?? stringValue(dictionary["appName"])
                        ?? stringValue(dictionary["title"])
                        ?? bundle
                    let appID = stringValue(dictionary["appAdamId"])
                        ?? stringValue(dictionary["adamId"])
                        ?? stringValue(dictionary["appId"])
                    found[bundle] = TestFlightApp(bundle: bundle, name: name, appID: appID)
                }
                for child in dictionary.values {
                    walk(child)
                }
            } else if let array = value as? [Any] {
                for child in array {
                    walk(child)
                }
            }
        }

        walk(root)
        return found.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
