import Foundation

public enum TFCookieJar {
    public static let storage: HTTPCookieStorage = {
        let group = AppGroupResolver.identifier
        if group.isEmpty { return HTTPCookieStorage.shared }
        return HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: group)
    }()
}

extension TFError {}

public enum TFNet {
    private static let stateLock = NSLock()
    private static var sessionPool: [SessionKey: URLSession] = [:]

    private struct SessionKey: Hashable {
        let storageID: ObjectIdentifier?
        let acceptCookies: Bool
    }

    public static func configuration(cookieStorage: HTTPCookieStorage? = nil) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 600
        if let cookieStorage { configuration.httpCookieStorage = cookieStorage }
        configuration.connectionProxyDictionary = [
            "HTTPEnable": 0,
            "HTTPSEnable": 0,
            "SOCKSEnable": 0,
            "HTTPProxy": "",
            "HTTPSProxy": "",
            "SOCKSProxy": ""
        ]
        return configuration
    }

    public static func session(cookieStorage: HTTPCookieStorage? = nil) -> URLSession {
        URLSession(configuration: configuration(cookieStorage: cookieStorage))
    }

    private static func pooledSession(cookieStorage: HTTPCookieStorage?,
                                      acceptCookies: Bool) -> URLSession {
        let key = SessionKey(storageID: cookieStorage.map { ObjectIdentifier($0) },
                             acceptCookies: acceptCookies)
        stateLock.lock()
        defer { stateLock.unlock() }
        if let existing = sessionPool[key] {
            return existing
        }
        let cfg = configuration(cookieStorage: cookieStorage)
        if acceptCookies {
            cfg.httpCookieAcceptPolicy = .always
            cfg.httpShouldSetCookies = true
        } else {
            cfg.httpCookieAcceptPolicy = .never
            cfg.httpShouldSetCookies = false
        }
        let created = URLSession(configuration: cfg)
        sessionPool[key] = created
        return created
    }

    public static func data(for request: URLRequest,
                            cookieStorage: HTTPCookieStorage? = .shared,
                            acceptCookies: Bool = true) async throws -> (Data, HTTPURLResponse) {
        let session = pooledSession(cookieStorage: cookieStorage, acceptCookies: acceptCookies)
        var attempt = 0
        while true {
            attempt += 1
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw TFError.malformed("没有 HTTP 响应")
                }
                return (data, http)
            } catch {
                guard attempt < 6, isTransient(error), !Task.isCancelled else { throw error }
                let delay = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            }
        }
    }

    private static func isTransient(_ error: Error) -> Bool {
        let ns = error as NSError
        let transient: Set<Int> = [
            NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost,
            NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorNotConnectedToInternet,
            NSURLErrorSecureConnectionFailed, 310, -2102
        ]
        if transient.contains(ns.code) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError, transient.contains(underlying.code) {
            return true
        }
        return false
    }
}
