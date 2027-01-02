import Foundation

public enum TFEndpoints {
    static func signedRequest(path: String, method: String, body: Data?, session: TFSession,
                              log: @escaping @Sendable (String) -> Void) async throws -> (Data, HTTPURLResponse) {
        let requestID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        var request = URLRequest(url: URL(string: TFConstants.host + path)!)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue(TFConstants.agent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Locale.preferredLanguages.first ?? "en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue(session.id, forHTTPHeaderField: "X-Session-Id")
        request.setValue(requestID, forHTTPHeaderField: "X-Request-Id")
        request.setValue(TFAPI.digest(sessionID: session.id, requestID: requestID, dsid: session.dsid),
                         forHTTPHeaderField: "X-Session-Digest")
        for key in ["X-Apple-AMD-M", "X-Apple-Store-Front", "X-Apple-Device-Model", "X-Apple-TA-Device"] {
            if let value = session.baseHeaders[key] { request.setValue(value, forHTTPHeaderField: key) }
        }
        if let body { request.httpBody = body }
        log("\(method) \(path)")
        let (data, response) = try await TFNet.data(for: request, cookieStorage: TFCookieJar.storage, acceptCookies: true)
        guard (200..<300).contains(response.statusCode) else {
            let text = String(decoding: data.prefix(400), as: UTF8.self)
            throw TFError.http(status: response.statusCode, path: path, body: TFRedaction.clean(text))
        }
        return (data, response)
    }

    static func account(_ session: TFSession) -> String {
        session.account.isEmpty ? session.dsid : session.account
    }

    public static func closeSession(session: TFSession,
                                    log: @escaping @Sendable (String) -> Void) async throws {
        _ = try await signedRequest(path: "/v1/session/close", method: "POST", body: nil,
                                    session: session, log: log)
        log("session closed")
    }

    public static func buildFramework(appID: String, buildID: String, session: TFSession,
                                      log: @escaping @Sendable (String) -> Void) async throws -> Data {
        let (data, _) = try await signedRequest(
            path: "/v3/accounts/\(account(session))/apps/\(appID)/builds/\(buildID)/framework",
            method: "GET", body: nil, session: session, log: log)
        return data
    }

    public static func buildEULA(appID: String, buildID: String, session: TFSession,
                                 log: @escaping @Sendable (String) -> Void) async throws -> Data {
        let (data, _) = try await signedRequest(
            path: "/v1/apps/\(appID)/builds/\(buildID)/eula",
            method: "GET", body: nil, session: session, log: log)
        return data
    }

    public static func buildPrivacyPolicy(appID: String, buildID: String, session: TFSession,
                                          log: @escaping @Sendable (String) -> Void) async throws -> Data {
        let (data, _) = try await signedRequest(
            path: "/v1/apps/\(appID)/builds/\(buildID)/privacyPolicy",
            method: "GET", body: nil, session: session, log: log)
        return data
    }

    public static func properties(session: TFSession,
                                  log: @escaping @Sendable (String) -> Void) async throws -> Data {
        do {
            let (data, _) = try await signedRequest(path: "/v3/properties/testflight",
                                                    method: "GET", body: nil, session: session, log: log)
            return data
        } catch let TFError.http(status, _, _) where status == 404 || status == 410 {
            let (data, _) = try await signedRequest(path: "/v2/properties/testflight",
                                                    method: "GET", body: nil, session: session, log: log)
            return data
        }
    }

    public static func screenshots(appID: String, session: TFSession,
                                   log: @escaping @Sendable (String) -> Void) async throws -> [URL] {
        let (data, _) = try await signedRequest(path: "/v1/apps/\(appID)/screenshots",
                                                method: "GET", body: nil, session: session, log: log)
        var urls: [URL] = []
        if let root = try? JSONSerialization.jsonObject(with: data) {
            func walk(_ node: Any) {
                if let dict = node as? [String: Any] {
                    for (key, value) in dict {
                        if let text = value as? String,
                           ["url", "screenshotUrl", "imageURL"].contains(key),
                           let url = URL(string: text), url.scheme?.hasPrefix("http") == true {
                            urls.append(url)
                        }
                        walk(value)
                    }
                } else if let list = node as? [Any] {
                    for item in list { walk(item) }
                }
            }
            walk(root)
        }
        return urls
    }

    public static func updatableApps(bundleIDs: [String], session: TFSession,
                                     log: @escaping @Sendable (String) -> Void) async throws -> Data {
        let items = bundleIDs.map { ["buildBundleID": $0] }
        let body = try JSONSerialization.data(withJSONObject: ["installedApps": items])
        let (data, _) = try await signedRequest(
            path: "/v4/accounts/\(account(session))/updatableApps",
            method: "POST", body: body, session: session, log: log)
        return data
    }

    public static func registerAPNSToken(_ token: Data, session: TFSession,
                                         log: @escaping @Sendable (String) -> Void) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "apnsToken": token.base64EncodedString()
        ])
        _ = try await signedRequest(path: "/v1/devices/apns", method: "POST", body: body,
                                    session: session, log: log)
    }

    public static func devices(session: TFSession,
                               log: @escaping @Sendable (String) -> Void) async throws -> Data {
        let (data, _) = try await signedRequest(path: "/v1/devices", method: "GET", body: nil,
                                                session: session, log: log)
        return data
    }

    public static func removeDevice(deviceID: String, session: TFSession,
                                    log: @escaping @Sendable (String) -> Void) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["deviceId": deviceID])
        _ = try await signedRequest(path: "/v1/devices/remove", method: "POST", body: body,
                                    session: session, log: log)
    }

    public static func acceptTerms(termsVersionID: String, session: TFSession,
                                   log: @escaping @Sendable (String) -> Void) async throws {
        let encoded = termsVersionID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? termsVersionID
        _ = try await signedRequest(path: "/v1/tc/\(encoded)/accept", method: "POST", body: nil,
                                    session: session, log: log)
    }

    public static func latestTerms(session: TFSession,
                                   log: @escaping @Sendable (String) -> Void) async throws -> Data {
        let (data, _) = try await signedRequest(path: "/v1/tc/latest", method: "GET", body: nil,
                                                session: session, log: log)
        return data
    }
}
