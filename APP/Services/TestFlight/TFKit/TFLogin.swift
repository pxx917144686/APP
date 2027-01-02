import AppleAuth
import Foundation

public enum TFLogin {
    public struct TrustedPhone: Identifiable, Sendable, Equatable {
        public let id: Int64
        public let displayNumber: String

        public init(id: Int64, displayNumber: String) {
            self.id = id
            self.displayNumber = displayNumber
        }
    }

    public enum VerificationChannel: Sendable, Equatable {
        case trustedDevice
        case sms(phoneDisplay: String?)
    }

    public actor PhoneRelay {
        private var waiting: CheckedContinuation<Int64, Error>?
        private var cancelled = false
        private let onRequest: (@Sendable ([TrustedPhone]) -> Void)?

        public init(onRequest: (@Sendable ([TrustedPhone]) -> Void)? = nil) {
            self.onRequest = onRequest
        }

        public func request(_ phones: [TrustedPhone]) async throws -> Int64 {
            if cancelled || Task.isCancelled {
                throw TFError.cancelled
            }
            onRequest?(phones)
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    if cancelled || Task.isCancelled {
                        continuation.resume(throwing: TFError.cancelled)
                        return
                    }
                    if let previous = waiting {
                        previous.resume(throwing: TFError.cancelled)
                    }
                    waiting = continuation
                }
            } onCancel: {
                Task { await self.cancel() }
            }
        }

        public func select(_ phoneID: Int64) {
            guard !cancelled else { return }
            if let waiting {
                self.waiting = nil
                waiting.resume(returning: phoneID)
            }
        }

        public func cancel() {
            cancelled = true
            waiting?.resume(throwing: TFError.cancelled)
            waiting = nil
        }
    }

    public actor CodeRelay {
        private var waiting: CheckedContinuation<String, Error>?
        private var pending: String?
        private var cancelled = false
        private let onRequest: (@Sendable () -> Void)?

        public init(onRequest: (@Sendable () -> Void)? = nil) {
            self.onRequest = onRequest
        }

        public func request() async throws -> String {
            if cancelled || Task.isCancelled {
                throw TFError.cancelled
            }
            if let pending {
                self.pending = nil
                return pending
            }
            onRequest?()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    if cancelled || Task.isCancelled {
                        continuation.resume(throwing: TFError.cancelled)
                        return
                    }
                    if let previous = waiting {
                        previous.resume(throwing: TFError.cancelled)
                    }
                    waiting = continuation
                }
            } onCancel: {
                Task { await self.cancel() }
            }
        }

        public func submit(_ code: String) {
            guard !cancelled else { return }
            let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if let waiting {
                self.waiting = nil
                waiting.resume(returning: trimmed)
            } else {
                pending = trimmed
            }
        }

        public func cancel() {
            cancelled = true
            pending = nil
            waiting?.resume(throwing: TFError.cancelled)
            waiting = nil
        }
    }

    private final class AuthDiagnosticBox: @unchecked Sendable {
        private let lock = NSLock()
        private var lastSummary: String?
        private var confirmed2FA = false
        private var retriedPost2FA503 = false

        func record(_ summary: String) {
            lock.lock()
            lastSummary = summary
            lock.unlock()
        }

        func snapshot() -> String? {
            lock.lock()
            defer { lock.unlock() }
            return lastSummary
        }

        func mark2FAConfirmed() {
            lock.lock()
            confirmed2FA = true
            lock.unlock()
        }

        func consumePost2FA503Retry() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard confirmed2FA, !retriedPost2FA503 else { return false }
            retriedPost2FA503 = true
            return true
        }
    }

    public static func signIn(email: String,
                              password: String,
                              relay: CodeRelay,
                              phoneRelay: PhoneRelay? = nil,
                              onChallenge: (@Sendable (VerificationChannel) -> Void)? = nil,
                              log: @escaping @Sendable (String) -> Void) async throws -> TFContext {
        try TFInvariants.check(log: log)
        let root = try supportDirectory()
        log("sign-in: prepare device identities")
        let stale = TFCookieJar.storage.cookies?.count ?? 0
        TFCookieJar.storage.removeCookies(since: .distantPast)
        TFStoreCapture.reset()
        log("sign-in: cleared " + String(stale) + " stored cookies")

        let diagnostics = AuthDiagnosticBox()
        var mac = try makeMacDevice(root: root, diagnostics: diagnostics, onChallenge: onChallenge, log: log)
        try await mac.provision()
        var macHeaders = try await mac.headers()
        let userAgent = TFConstants.storeUserAgent
        let rinfo = macHeaders["X-Apple-I-MD-RINFO"] ?? "?"
        log("sign-in: mac identity ready, rinfo " + rinfo + ", user agent pinned to the Store line")

        var iphone = try await makeIPhoneDevice(root: root, userAgent: userAgent,
                                                diagnostics: diagnostics, onChallenge: onChallenge, log: log)
        let selectPhoneCallback: (@Sendable ([TrustedPhoneNumber]) async throws -> Int64)? = phoneRelay.map { phoneRelay in
            { @Sendable phones in
                let choices = phones.map { TrustedPhone(id: $0.id, displayNumber: $0.displayNumber) }
                if choices.count == 1, let only = choices.first {
                    log("sign-in: single trusted SMS number, auto-selecting")
                    onChallenge?(.sms(phoneDisplay: only.displayNumber))
                    return only.id
                }
                log("sign-in: SMS phone selection requested (" + String(choices.count) + " number(s))")
                let chosen = try await phoneRelay.request(choices)
                if let match = choices.first(where: { $0.id == chosen }) {
                    onChallenge?(.sms(phoneDisplay: match.displayNumber))
                }
                return chosen
            }
        }
        let verification = Verification(selectPhone: selectPhoneCallback,
                                        code: { try await relay.request() })
        log("sign-in: GSA login (two-factor may be required)")
        var account: AccountSession?
        var identityRotations = 0
        let maxIdentityRotations = 40
        while account == nil {
            do {
                account = try await iphone.device.login(email: email, password: password,
                                                        verification: verification)
            } catch {
                if case TFError.cancelled = error { throw error }
                if error is CancellationError || (error as NSError).code == NSURLErrorCancelled { throw error }
                if Self.isAnisetteRejected(error), identityRotations < maxIdentityRotations {
                    identityRotations += 1
                    log("sign-in: iphone identity refused by Apple (-29004), rotating "
                        + String(identityRotations) + "/" + String(maxIdentityRotations))
                    try Task.checkCancellation()
                    try? await iphone.device.close()
                    try? FileManager.default.removeItem(at: iphone.directory)
                    let fresh = try await provisionIPhoneDevice(
                        in: iphone.directory, userAgent: userAgent,
                        diagnostics: diagnostics, onChallenge: onChallenge, log: log
                    )
                    iphone = (device: fresh, directory: iphone.directory)
                    continue
                }
                if let detail = diagnostics.snapshot(), !detail.isEmpty {
                    let base = shortDescription(error)
                    throw TFError.malformed("\(base) [\(detail)]")
                }
                throw error
            }
        }
        guard let account else {
            throw TFError.malformed("GSA login returned no account session")
        }
        log("sign-in: account session established, id length " + String(account.accountID.count))
        guard let accountDsid = dsid(from: account) else {
            throw TFError.malformed("PET 里没有 DsPrsId，无法确定本次登录的 dsid")
        }
        log("sign-in: PET dsid …" + String(accountDsid.suffix(4)))

        AccountScope.activate(dsid: accountDsid, log: log)

        log("sign-in: exchange PET for a store session (a throw here is tolerated)")
        var storeError: Error?
        let maxStoreAttempts = 5
        for attempt in 1...maxStoreAttempts {
            do {
                let store = try await mac.loginStoreWithPET(email: email, account: account)
                captureStoreAMDM(store, log: log)
                log("sign-in: store session ready, storefront " + store.storefront)
                storeError = nil
                break
            } catch {
                storeError = error
                log("sign-in: store exchange attempt " + String(attempt) + "/"
                    + String(maxStoreAttempts) + " threw (" + shortDescription(error) + ")")
                guard attempt < maxStoreAttempts,
                      let wait = Self.storeRetryDelay(error: error, attempt: attempt) else { break }
                log("sign-in: store exchange retry in " + String(wait) + "s")
                try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000)
                try Task.checkCancellation()
            }
        }
        if let storeError {
            let targetDsid = dsid(from: account) ?? ""
            var hasSignedCookie = targetDsid.isEmpty ? false : (TFCookieJar.storage.cookies ?? []).contains {
                $0.name == "mz_at_ssl-" + targetDsid && !$0.value.isEmpty
            }
            if !hasSignedCookie, mac.info.serialNumber == nil, !Self.isRateLimited(storeError) {
                log("sign-in: store exchange failed with an identity that has no serial; rotating the Mac identity once")
                try? await mac.close()
                let macDirectory = root.appendingPathComponent("mac", isDirectory: true)
                try? FileManager.default.removeItem(at: macDirectory)
                do {
                    let freshMac = try makeMacDevice(root: root, diagnostics: diagnostics,
                                                     onChallenge: onChallenge, log: log)
                    try await freshMac.provision()
                    let freshHeaders = try await freshMac.headers()
                    let store = try await freshMac.loginStoreWithPET(email: email, account: account)
                    captureStoreAMDM(store, log: log)
                    mac = freshMac
                    macHeaders = freshHeaders
                    hasSignedCookie = true
                    log("sign-in: Mac identity rotated, store session ready, storefront " + store.storefront)
                } catch {
                    log("sign-in: Mac identity rotation did not complete (" + shortDescription(error) + ")")
                }
            }
            if !hasSignedCookie {
                if Self.isRateLimited(storeError) {
                    throw TFError.http(status: 429, path: "Mac Store exchange", body: "")
                }
                throw TFError.malformed("商店会话建立失败：" + shortDescription(storeError))
            }
            log("sign-in: store exchange threw (" + shortDescription(storeError) + "), cookies are the source of truth")
        }

        let context = try StoreContextBuilder.contextFromCookies(dsid: accountDsid,
                                                                 macHeaders: macHeaders, log: log)
        do {
            try AccountScope.store(dsid: accountDsid, wireCookies: TFStoreCapture.cookies, log: log)
        } catch {
            log("jar: 快照未写入（" + shortDescription(error) + "），本次仍可继续")
        }
        log("sign-in: " + context.summary)
        return context
    }

    public static func restoreContextFromSnapshot(dsid: String,
                                                  currentDsid: String? = nil,
                                                  amdm: String,
                                                  storeFront: String?,
                                                  log: @escaping @Sendable (String) -> Void) throws -> TFContext {
        try TFInvariants.check(log: log)
        if let currentDsid, currentDsid != dsid {
            AccountScope.writeBack(dsid: currentDsid)
        }
        AccountScope.clearSharedCookies()
        TFStoreCapture.reset()
        defer { TFStoreCapture.reset() }
        guard !dsid.isEmpty, !amdm.isEmpty else {
            throw TFError.malformed("缺少可复用的 TestFlight 会话凭据")
        }
        guard let snapshot = AccountScope.cookies(for: dsid) else {
            throw TFError.malformed("账号未保存 cookie 快照")
        }
        AccountScope.activate(dsid: dsid, currentDsid: nil, log: log)
        TFStoreCapture.amdm = amdm
        TFStoreCapture.storeFront = storeFront
        TFStoreCapture.cookies = snapshot
        let context = try StoreContextBuilder.contextFromCookies(dsid: dsid, macHeaders: [:], log: log)
        log("restore: " + context.summary)
        return context
    }

    private static func captureStoreAMDM(_ store: StoreSession,
                                         log: @escaping @Sendable (String) -> Void) {
        guard TFStoreCapture.amdm?.isEmpty ?? true else { return }
        let urls = [
            "https://auth.itunes.apple.com/auth/v1/otp/1.5/finish",
            "https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/buyProduct",
            "https://testflight.apple.com/v1/session/authenticate",
        ]
        for text in urls {
            guard let url = URL(string: text),
                  let headers = try? store.headers(for: url),
                  let amdm = headers.first(where: { $0.key.lowercased() == "x-apple-amd-m" })?.value,
                  !amdm.isEmpty else { continue }
            TFStoreCapture.amdm = amdm
            log("sign-in: captured X-Apple-AMD-M from store session (" + String(amdm.count) + " chars)")
            return
        }
    }

    static func dsid(from account: AccountSession) -> String? {
        guard let plist = try? PropertyListSerialization.propertyList(from: account.plist, format: nil),
              let fields = plist as? [String: Any] else { return nil }
        if let text = fields["DsPrsId"] as? String, !text.isEmpty { return text }
        if let number = fields["DsPrsId"] as? Int { return String(number) }
        if let number = fields["DsPrsId"] as? Int64 { return String(number) }
        if let number = fields["DsPrsId"] as? NSNumber { return number.stringValue }
        return nil
    }

    static func isRetryableStoreError(_ error: Error) -> Bool {
        if let status = storeHTTPStatus(error) {
            return status == 429 || (500...599).contains(status)
        }
        return isTransientNetworkError(error)
    }

    private static func isTransientNetworkError(_ error: Error) -> Bool {
        let ns = error as NSError
        let transient: Set<Int> = [
            NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost,
            NSURLErrorNotConnectedToInternet, NSURLErrorDNSLookupFailed, NSURLErrorCannotFindHost,
            310, -2102
        ]
        if transient.contains(ns.code) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError, transient.contains(underlying.code) {
            return true
        }
        let text = shortDescription(error).lowercased()
        return text.contains("timed out") || text.contains("timeout")
            || text.contains("connection reset") || text.contains("network connection was lost")
            || text.contains("网络连接")
    }

    private static func storeHTTPStatus(_ error: Error) -> Int? {
        let text = shortDescription(error)
        guard let range = text.range(of: "HTTP ([0-9]{3})", options: .regularExpression) else {
            return nil
        }
        return Int(text[range].filter(\.isNumber))
    }

    private static func isRateLimited(_ error: Error) -> Bool {
        storeHTTPStatus(error) == 429
    }

    private static func storeRetryDelay(error: Error, attempt: Int) -> Int? {
        guard isRetryableStoreError(error) else { return nil }
        let index = min(max(attempt - 1, 0), 3)
        if isRateLimited(error) {
            return [30, 60, 120, 180][index]
        }
        if isTransientNetworkError(error) {
            return [2, 4, 8, 15][index]
        }
        return [10, 20, 40, 60][index]
    }

    static func cookieBelongs(_ name: String, dsid: String) -> Bool {
        let tail = name.split(separator: "-").last.map(String.init) ?? ""
        guard tail.count >= 6, tail.allSatisfy(\.isNumber) else { return true }
        return tail == dsid
    }

    static func purgeForeignCookies(dsid: String, log: @escaping @Sendable (String) -> Void) {
        let all = TFCookieJar.storage.cookies ?? []
        var dropped = 0
        for cookie in all where cookie.domain.contains("apple.com") {
            let isOurs = cookie.name == "X-Dsid"
                ? cookie.value == dsid
                : cookieBelongs(cookie.name, dsid: dsid)
            if !isOurs {
                TFCookieJar.storage.deleteCookie(cookie)
                dropped += 1
            }
        }
        if dropped > 0 { log("sign-in: dropped " + String(dropped) + " cookie(s) from another account") }
    }

    @available(*, unavailable, message: "唯一入口是 StoreContextBuilder.contextFromCookies")
    static func legacyContextFromCookies(dsid: String,
                                         macHeaders: [String: String],
                                         log: @escaping @Sendable (String) -> Void) throws -> TFContext {
        throw TFError.malformed("retired: use StoreContextBuilder.contextFromCookies")
    }

    private static func supportDirectory() throws -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory = base.appendingPathComponent("TestFlightKit", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func isAnisetteRejected(_ error: Error) -> Bool {
        let text = shortDescription(error)
        return text.contains("-29004") && text.localizedCaseInsensitiveContains("GrandSlam")
    }

    private static func hasStaleSerial(_ directory: URL) -> Bool {
        let url = directory.appendingPathComponent("identity.json")
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let serial = object["serial_number"] as? String else { return false }
        return serial != TFConstants.deviceSerial
    }

    private static func provisionIPhoneDevice(in directory: URL,
                                               userAgent: String?,
                                               diagnostics: AuthDiagnosticBox,
                                               onChallenge: (@Sendable (VerificationChannel) -> Void)?,
                                               log: @escaping @Sendable (String) -> Void) async throws -> Device {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if hasStaleSerial(directory) {
            try? FileManager.default.removeItem(at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            log("sign-in: iphone identity rotated (stale serial)")
        }
        let hasIdentity = FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("identity.json").path
        )
        let device = try Device(directory: directory,
                                platform: .iphone,
                                serialNumber: hasIdentity ? nil : TFConstants.deviceSerial,
                                transport: transport(diagnostics: diagnostics, onChallenge: onChallenge, log: log),
                                userAgent: userAgent,
                                clientInfo: TFConstants.authClientInfo,
                                headers: ["X-Apple-Locale": "en_US",
                                          "Accept-Language": "en-US",
                                          "X-Apple-I-TimeZone": "UTC"])
        try await device.provision()
        return device
    }

    private static func makeIPhoneDevice(root: URL, userAgent: String?,
                                         diagnostics: AuthDiagnosticBox,
                                         onChallenge: (@Sendable (VerificationChannel) -> Void)?,
                                         log: @escaping @Sendable (String) -> Void) async throws -> (device: Device, directory: URL) {
        var lastError: Error?
        var fallbackDevice: (device: Device, directory: URL)?
        for index in 1...4 {
            let directory = root.appendingPathComponent("iphone-" + String(index), isDirectory: true)
            let hadCachedState = FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("identity.json").path
            )
            do {
                var device = try await provisionIPhoneDevice(
                    in: directory, userAgent: userAgent,
                    diagnostics: diagnostics, onChallenge: onChallenge, log: log
                )
                var headers = try await device.headers()
                var rinfo = headers["X-Apple-I-MD-RINFO"] ?? "?"
                log("sign-in: iphone identity attempt " + String(index) + ", rinfo " + rinfo)
                if rinfo == "67437824", hadCachedState {
                    try? await device.close()
                    try? FileManager.default.removeItem(at: directory)
                    device = try await provisionIPhoneDevice(
                        in: directory, userAgent: userAgent,
                        diagnostics: diagnostics, onChallenge: onChallenge, log: log
                    )
                    headers = try await device.headers()
                    rinfo = headers["X-Apple-I-MD-RINFO"] ?? "?"
                    log("sign-in: iphone identity attempt " + String(index) + " refreshed, rinfo " + rinfo)
                }
                if rinfo != "67437824" { return (device: device, directory: directory) }
                fallbackDevice = (device: device, directory: directory)
            } catch {
                lastError = error
                log("sign-in: iphone identity " + String(index) + " unusable, " + shortDescription(error))
            }
        }
        if let fallbackDevice {
            log("sign-in: all iphone slots returned rinfo 67437824, proceeding with fallback identity")
            return fallbackDevice
        }
        throw lastError ?? TFError.malformed("no usable iphone identity")
    }

    private static func makeMacDevice(root: URL,
                                      diagnostics: AuthDiagnosticBox,
                                      onChallenge: (@Sendable (VerificationChannel) -> Void)?,
                                      log: @escaping @Sendable (String) -> Void) throws -> Device {
        let directory = root.appendingPathComponent("mac", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if hasStaleSerial(directory) {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            log("sign-in: mac identity rotated (stale serial)")
        }
        let hasIdentity = FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("identity.json").path
        )
        return try Device(directory: directory,
                          platform: .mac,
                          model: TFConstants.macModel,
                          macOSVersion: TFConstants.macOSVersion,
                          macOSBuild: TFConstants.macOSBuild,
                          serialNumber: hasIdentity ? nil : TFConstants.deviceSerial,
                          transport: transport(diagnostics: diagnostics, onChallenge: onChallenge, log: log),
                          userAgent: TFConstants.storeUserAgent,
                          clientInfo: TFConstants.authClientInfo)
    }

    private static func transport(diagnostics: AuthDiagnosticBox,
                                  onChallenge: (@Sendable (VerificationChannel) -> Void)?,
                                  log: @escaping @Sendable (String) -> Void) -> HTTPTransport {
        { request in
            var request = request
            request.timeoutInterval = 30
            var (data, http) = try await TFNet.data(for: request, cookieStorage: TFCookieJar.storage, acceptCookies: true)
            let host = request.url?.host ?? "?"
            let path = request.url?.path ?? "/"
            let method = request.httpMethod ?? "GET"
            if path.contains("/grandslam/"), http.statusCode == 503, diagnostics.consumePost2FA503Retry() {
                log("  request " + method + " " + host + path + " -> 503 right after 2FA, waiting 1.5s and retrying once")
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                (data, http) = try await TFNet.data(for: request, cookieStorage: TFCookieJar.storage, acceptCookies: true)
            }
            let status = http.statusCode
            log("  request " + method + " " + host + path
                + " -> " + String(status) + ", " + String(data.count) + " B")

            if path.contains("/grandslam/") {
                let fields = request.allHTTPHeaderFields ?? [:]
                let bodyBytes = request.httpBody?.count ?? -1
                let ua = fields["User-Agent"] ?? "-"
                let ci = fields["X-MMe-Client-Info"] ?? fields["X-Apple-Client-Info"] ?? "-"
                let app = fields["X-Apple-Client-App-Name"] ?? "-"
                let tz = fields["X-Apple-I-TimeZone"] ?? "-"
                let rinfo = fields["X-Apple-I-MD-RINFO"] ?? "-"
                let locale = fields["X-Apple-I-Locale"] ?? "-"
                let lang = fields["Accept-Language"] ?? "-"
                let names = fields.keys.sorted().joined(separator: ",")
                log("    gs body=" + String(bodyBytes) + " headers=" + String(fields.count))
                log("    gs ua=[" + ua + "]")
                log("    gs ci=[" + ci + "] app=[" + app + "]")
                log("    gs tz=[" + tz + "] rinfo=[" + rinfo + "] locale=[" + locale + "] lang=[" + lang + "]")
                log("    gs names=" + names)
            }

            if host.lowercased().hasSuffix("apple.com") {
                if let amdm = request.value(forHTTPHeaderField: "X-Apple-AMD-M"), !amdm.isEmpty {
                    TFStoreCapture.amdm = amdm
                    log("    captured X-Apple-AMD-M (" + String(amdm.count) + " chars) from request " + path)
                } else if let entry = http.allHeaderFields.first(where: {
                    ($0.key as? String)?.lowercased() == "x-apple-amd-m"
                }), !String(describing: entry.value).isEmpty {
                    let amdm = String(describing: entry.value)
                    TFStoreCapture.amdm = amdm
                    log("    captured X-Apple-AMD-M (" + String(amdm.count) + " chars) from response " + path)
                }
                if path.contains("trustedDeviceSecondaryAuth") {
                    onChallenge?(.trustedDevice)
                } else if path == "/auth" || path.hasPrefix("/auth/verify/phone") {
                    inspectGSAAuthResponse(data: data, status: status, method: method, path: path,
                                           diagnostics: diagnostics, onChallenge: onChallenge, log: log)
                }
                let is2FAConfirm = status == 200
                    && (path == "/auth/verify/phone/securitycode" || path.contains("validateCode"))
                if is2FAConfirm {
                    diagnostics.mark2FAConfirmed()
                    for cookie in TFCookieJar.storage.cookies ?? []
                    where cookie.domain.contains("gsa.apple.com") {
                        TFCookieJar.storage.deleteCookie(cookie)
                    }
                    try? await Task.sleep(nanoseconds: 800_000_000)
                }
            }

            let headers = http.allHeaderFields.compactMap { key, value -> HTTPHeader? in
                guard let key = key as? String else { return nil }
                return HTTPHeader(key, String(describing: value))
            }
            if path.contains("/auth/v1/") {
                if let front = http.value(forHTTPHeaderField: "x-set-apple-store-front") {
                    TFStoreCapture.storeFront = front
                    log("    captured store front " + front)
                }
                let raw = http.value(forHTTPHeaderField: "Set-Cookie") ?? ""
                for pair in raw.split(separator: ",") {
                    let head = pair.split(separator: ";").first.map(String.init) ?? ""
                    let parts = head.split(separator: "=", maxSplits: 1).map(String.init)
                    guard parts.count == 2 else { continue }
                    let name = parts[0].trimmingCharacters(in: .whitespaces)
                    let value = parts[1].trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty, !value.isEmpty { TFStoreCapture.cookies[name] = value }
                }
            }
            let cookieNames = HTTPCookie.cookies(withResponseHeaderFields: http.allHeaderFields as? [String: String] ?? [:],
                                                 for: request.url ?? TFGSA.url)
                .map(\.name)
                .sorted()
            if !cookieNames.isEmpty {
                log("    cookies set: " + cookieNames.joined(separator: ","))
            }
            return HTTPResponse(status: status, body: data, headers: headers)
        }
    }

    private static func inspectGSAAuthResponse(data: Data,
                                               status: Int,
                                               method: String,
                                               path: String,
                                               diagnostics: AuthDiagnosticBox,
                                               onChallenge: (@Sendable (VerificationChannel) -> Void)?,
                                               log: @escaping @Sendable (String) -> Void) {
        guard !data.isEmpty,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return
        }
        let container = (json["phoneNumberVerification"] as? [String: Any]) ?? json
        let phones = container["trustedPhoneNumbers"] as? [[String: Any]] ?? []
        if method == "GET", path == "/auth", status == 200 || status == 201 {
            let singleDisplay: String? = phones.count == 1
                ? (phones.first?["numberWithDialCode"] as? String)
                : nil
            onChallenge?(.sms(phoneDisplay: singleDisplay))
        }

        var parts: [String] = []
        var summaryBits: [String] = []
        if !phones.isEmpty {
            parts.append("phones=\(phones.count)")
        }
        if let authType = json["authenticationType"] as? String, !authType.isEmpty {
            parts.append("type=\(authType)")
        }
        if let noTrusted = json["noTrustedDevices"] as? Bool, noTrusted {
            parts.append("noTrustedDevices=true")
        }
        if let sec = (container["securityCode"] as? [String: Any]) ?? (json["securityCode"] as? [String: Any]) {
            for key in ["tooManyCodesSent", "tooManyCodesValidated", "securityCodeLocked", "securityCodeCooldown"] {
                if let flag = sec[key] as? Bool, flag {
                    parts.append("\(key)=true")
                    summaryBits.append(key)
                }
            }
        }
        let rawErrors = (json["serviceErrors"] as? [[String: Any]])
            ?? (container["serviceErrors"] as? [[String: Any]])
            ?? []
        if !rawErrors.isEmpty {
            var errorTexts: [String] = []
            for item in rawErrors.prefix(3) {
                let codeStr: String
                if let c = item["code"] as? String, !c.isEmpty {
                    codeStr = c
                } else if let c = item["code"] as? Int {
                    codeStr = String(c)
                } else {
                    codeStr = "?"
                }
                let rawMsg = (item["message"] as? String) ?? (item["title"] as? String) ?? ""
                let cleanMsg = TFRedaction.clean(rawMsg.replacingOccurrences(of: "\n", with: " "))
                let shortMsg = String(cleanMsg.prefix(120))
                errorTexts.append(shortMsg.isEmpty ? "code=\(codeStr)" : "code=\(codeStr) \(shortMsg)")
                summaryBits.append("code=\(codeStr)")
            }
            parts.append("errors=[\(errorTexts.joined(separator: "; "))]")
        }
        if !parts.isEmpty {
            log("    auth meta: " + parts.joined(separator: " "))
        }
        if status >= 400 || !rawErrors.isEmpty {
            if !summaryBits.isEmpty {
                diagnostics.record(summaryBits.joined(separator: ", "))
            }
        }
    }

    public static func shortDescription(_ error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        return TFRedaction.clean(text.replacingOccurrences(of: "\n", with: " "))
    }
}
