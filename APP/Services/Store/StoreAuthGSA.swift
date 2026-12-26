import Foundation
import AppleAuth

enum StoreGSALoginError: LocalizedError {
    case cancelled
    case missingCookies
    case missingSession

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "login_sms_cancelled".localized
        case .missingCookies:
            return "auth_err_incomplete_credentials".localized
        case .missingSession:
            return "auth_err_no_valid_data".localized
        }
    }
}

final class StoreGSACookies: @unchecked Sendable {
    private let jar: HTTPCookieStorage
    private let session: URLSession

    init() {
        jar = HTTPCookieStorage() ?? HTTPCookieStorage.shared
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 90
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
    }

    func transport() -> HTTPTransport {
        return { [self] request in
            var prepared = request
            if let url = request.url {
                let cookies = jar.cookies(for: url) ?? []
                if !cookies.isEmpty {
                    for (key, value) in HTTPCookie.requestHeaderFields(with: cookies) {
                        prepared.setValue(value, forHTTPHeaderField: key)
                    }
                }
            }
            var response = try await send(prepared)
            if request.url?.path.contains("/grandslam/") == true, response.status == 503 {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                response = try await send(prepared)
            }
            return response
        }
    }

    private func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, http) = try await session.data(for: request)
        guard let http = http as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if let url = http.url, let fields = http.allHeaderFields as? [String: String] {
            let parsed = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
            jar.setCookies(parsed, for: url, mainDocumentURL: url)
        }
        var headers: [HTTPHeader] = []
        for (key, value) in http.allHeaderFields {
            headers.append(HTTPHeader(String(describing: key), String(describing: value)))
        }
        return HTTPResponse(status: http.statusCode, body: data, headers: headers)
    }

    func values() -> [String: String] {
        let all = jar.cookies ?? []
        var values: [String: String] = [:]
        for cookie in all where cookie.domain.contains("apple.com") {
            values[cookie.name] = cookie.value
        }
        return values
    }

    func formattedCookies() -> [String] {
        let all = jar.cookies ?? []
        return all.compactMap { cookie in
            guard cookie.domain.contains("apple.com"), !cookie.value.isEmpty else { return nil }
            return "\(cookie.name)=\(cookie.value)"
        }
    }
}

@MainActor
enum StoreGSALogin {
    static func login(email: String, password: String,
                      phoneRelay: TFLogin.PhoneRelay?, codeRelay: TFLogin.CodeRelay) async throws -> Account {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TestFlightKit", isDirectory: true)
        let macDir = root.appendingPathComponent("mac", isDirectory: true)
        try FileManager.default.createDirectory(at: macDir, withIntermediateDirectories: true)

        let cookies = StoreGSACookies()
        let device = try Device(directory: macDir,
                                platform: .mac,
                                model: TFConstants.macModel,
                                macOSVersion: TFConstants.macOSVersion,
                                macOSBuild: TFConstants.macOSBuild,
                                transport: cookies.transport(),
                                userAgent: TFConstants.storeUserAgent,
                                clientInfo: TFConstants.authClientInfo,
                                headers: ["X-Apple-Locale": "en_US",
                                          "Accept-Language": "en-US",
                                          "X-Apple-I-TimeZone": "UTC"])
        try await device.provision()

        let verification = Verification(
            method: .automatic,
            selectPhone: { [weak phoneRelay] phones in
                guard let phoneRelay else { throw TFError.cancelled }
                let mapped = phones.map { TFLogin.TrustedPhone(id: $0.id, displayNumber: $0.displayNumber) }
                if mapped.count == 1, let only = mapped.first {
                    return only.id
                }
                return try await phoneRelay.request(mapped)
            },
            code: { [weak codeRelay] in
                guard let codeRelay else { throw TFError.cancelled }
                return try await codeRelay.request()
            }
        )
        let session = try await device.login(email: email, password: password, verification: verification)
        var storefront: String?
        if let store = try? await device.loginStoreWithPET(email: email, account: session) {
            storefront = store.storefront
        }
        try await device.close()

        let cookieValues = cookies.values()
        var dsid = cookieValues["X-Dsid"] ?? ""
        if dsid.isEmpty {
            for name in cookieValues.keys where name.hasPrefix("mz_at_ssl-") {
                dsid = String(name.dropFirst("mz_at_ssl-".count))
                break
            }
        }
        guard !dsid.isEmpty else { throw StoreGSALoginError.missingCookies }
        let token = cookieValues["X-Token"] ?? ""
        let pod = cookieValues["itspod"] ?? ""
        let cookieList = cookies.formattedCookies()
        guard !cookieList.isEmpty else { throw StoreGSALoginError.missingCookies }
        let cookieString = cookieList.joined(separator: "; ")
        let front = storefront ?? ""
        let shortFront = front.split(separator: ",").first.map(String.init) ?? ""
        let country = Apple.storeFrontCountryMap[shortFront] ?? (cookieValues["X-Dsid"] != nil ? "" : "")
        let resolvedFront = front.isEmpty ? "143441-1,34" : front

        let account = Account(
            name: email.components(separatedBy: "@").first ?? "account_default_name".localized,
            email: email,
            firstName: "",
            lastName: "",
            passwordToken: token,
            directoryServicesIdentifier: dsid,
            dsPersonId: dsid,
            cookies: cookieList,
            countryCode: country.isEmpty ? "US" : country,
            pod: pod,
            storeResponse: Account.AccountStoreResponse(
                directoryServicesIdentifier: dsid,
                passwordToken: token,
                storeFront: resolvedFront),
            deviceGUID: GUIDCache.shared.get())
        AuthCookieCache.shared.set(dsid: dsid, cookies: [cookieString])
        AuthCookieCache.persistCookie(cookieString, for: dsid)
        if !pod.isEmpty {
            AccountPodCache.shared.set(dsid: dsid, pod: pod)
        }
        await AppleStorefrontDiscovery.refreshIfNeeded(for: country.isEmpty ? "US" : country)
        return account
    }
}
