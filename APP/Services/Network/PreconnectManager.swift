import Foundation
import Network

@MainActor
final class PreconnectManager {
    static let shared = PreconnectManager()

    struct Origin: Hashable {
        let scheme: String
        let host: String
        let port: Int

        init?(_ url: URL) {
            guard let scheme = url.scheme?.lowercased(),
                  let host = url.host?.lowercased(),
                  !host.isEmpty else { return nil }
            guard scheme == "https" || scheme == "http" else { return nil }
            self.scheme = scheme
            self.host = host
            if let port = url.port {
                self.port = port
            } else {
                self.port = scheme == "https" ? 443 : 80
            }
        }

        var usesTLS: Bool { scheme == "https" }
    }

    struct PreconnectRequest {
        let origin: Origin?
        var numConnections: Int = 1
        var allowCredentials: Bool = true
        var networkIsolationKey: NetworkIsolationKey

        init(url: URL, numConnections: Int = 1, allowCredentials: Bool = true, networkIsolationKey: NetworkIsolationKey) {
            self.origin = Origin(url)
            self.numConnections = numConnections
            self.allowCredentials = allowCredentials
            self.networkIsolationKey = networkIsolationKey
        }
    }

    enum PreconnectResult {
        case succeeded
        case failed
        case canceled
        case skipped
    }

    private let maxInflightPreconnects = 4
    private let preconnectTimeout: TimeInterval = 10
    private let holdDuration: TimeInterval = 3
    private let originCooldown: TimeInterval = 60

    private var inflight: [Origin: NWConnection] = [:]
    private var completedAt: [Origin: Date] = [:]
    private var failures = BackoffEntryRegistry(policy: .cacheRevalidation)
    private var timeoutTasks: [Origin: Task<Void, Never>] = [:]

    private init() {}

    var inflightCount: Int { inflight.count }

    func maybePreconnect(_ url: URL, networkIsolationKey: NetworkIsolationKey) {
        preconnect(
            PreconnectRequest(url: url, networkIsolationKey: networkIsolationKey),
            completion: nil
        )
    }

    func preconnectOnRedirect(
        from previous: URL,
        to next: URL,
        networkIsolationKey: NetworkIsolationKey
    ) {
        guard let previousOrigin = Origin(previous), let nextOrigin = Origin(next) else { return }
        guard previousOrigin != nextOrigin else { return }
        maybePreconnect(next, networkIsolationKey: networkIsolationKey)
    }

    @discardableResult
    func preconnect(_ request: PreconnectRequest, completion: ((PreconnectResult) -> Void)?) -> PreconnectResult {
        guard request.numConnections > 0, let origin = request.origin, !origin.host.isEmpty else {
            completion?(.skipped)
            return .skipped
        }
        if inflight[origin] != nil {
            completion?(.skipped)
            return .skipped
        }
        if let completed = completedAt[origin], Date().timeIntervalSince(completed) < originCooldown {
            completion?(.skipped)
            return .skipped
        }
        if inflight.count >= maxInflightPreconnects {
            completion?(.skipped)
            return .skipped
        }
        let backoffKey = "\(request.networkIsolationKey.cachePartitionKey)|\(origin.host):\(origin.port)"
        if failures.shouldRejectRequest(for: backoffKey) {
            completion?(.skipped)
            return .skipped
        }

        DNSWarmer.warm(host: origin.host)
        let connection = makeConnection(for: origin)
        inflight[origin] = connection
        let timeoutInterval = preconnectTimeout
        let timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeoutInterval * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            guard self.inflight[origin] === connection else { return }
            self.finish(origin: origin, backoffKey: backoffKey, result: .failed, completion: completion)
        }
        timeoutTasks[origin] = timeout

        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    // Same identity guard as .failed: after a timeout already retired
                    // this connection, a late .ready must not evict its replacement.
                    if self.inflight[origin] === connection {
                        self.finish(origin: origin, backoffKey: backoffKey, result: .succeeded, completion: completion)
                    }
                case .failed, .cancelled:
                    if self.inflight[origin] === connection {
                        self.finish(origin: origin, backoffKey: backoffKey, result: .failed, completion: completion)
                    }
                default:
                    break
                }
            }
        }
        connection.start(queue: .global(qos: .utility))
        return .succeeded
    }

    func cancelAll() {
        for (_, task) in timeoutTasks { task.cancel() }
        timeoutTasks.removeAll()
        for (_, connection) in inflight { connection.cancel() }
        inflight.removeAll()
    }

    private func finish(
        origin: Origin,
        backoffKey: String,
        result: PreconnectResult,
        completion: ((PreconnectResult) -> Void)?
    ) {
        timeoutTasks[origin]?.cancel()
        timeoutTasks[origin] = nil
        guard let connection = inflight.removeValue(forKey: origin) else {
            completion?(.skipped)
            return
        }
        switch result {
        case .succeeded:
            failures.informResult(for: backoffKey, succeeded: true)
            completedAt[origin] = Date()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(holdDuration * 1_000_000_000))
                connection.cancel()
            }
        case .failed:
            failures.informResult(for: backoffKey, succeeded: false)
            connection.cancel()
        case .canceled, .skipped:
            connection.cancel()
        }
        completion?(result)
    }

    private func makeConnection(for origin: Origin) -> NWConnection {
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(origin.host),
            port: NWEndpoint.Port(rawValue: UInt16(clamping: origin.port)) ?? (origin.usesTLS ? .https : .http)
        )
        let parameters: NWParameters
        if origin.usesTLS {
            let tlsOptions = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, origin.host)
            parameters = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        } else {
            parameters = NWParameters.tcp
        }
        parameters.serviceClass = .responsiveData
        return NWConnection(to: endpoint, using: parameters)
    }
}

enum DNSWarmer {
    private static let queue = DispatchQueue(label: "com.app.dnswarmer", qos: .utility, attributes: .concurrent)

    static func warm(host: String) {
        guard !host.isEmpty else { return }
        queue.async {
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            var result: UnsafeMutablePointer<addrinfo>?
            let status = getaddrinfo(host, "443", &hints, &result)
            if let result {
                freeaddrinfo(result)
            }
            _ = status
        }
    }

    static func warm(_ url: URL) {
        guard let host = url.host else { return }
        warm(host: host)
    }
}
