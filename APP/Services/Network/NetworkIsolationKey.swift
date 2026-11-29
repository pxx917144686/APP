import Foundation

enum NetworkIsolationPartition: Int, Hashable {
    case kGeneral = 0
    case kFedCmUncredentialedRequests = 2
    case kDnsOverHttps = 3
    case kSharedWorkerSameSiteCookiesNone = 4

    var cacheKeyString: String {
        switch self {
        case .kGeneral: return ""
        case .kFedCmUncredentialedRequests: return "fedcm-uncredentialed-requests"
        case .kDnsOverHttps: return "dns-over-https"
        case .kSharedWorkerSameSiteCookiesNone: return "shared-worker-same-site-cookies-none"
        }
    }
}

struct SchemefulSite: Hashable, Comparable {
    private enum Storage: Hashable {
        case tuple(scheme: String, registrableDomain: String)
        case opaque(precursor: String?)
    }

    private let storage: Storage

    init(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            let precursor = url.absoluteString.isEmpty ? nil : url.absoluteString
            storage = .opaque(precursor: precursor)
            return
        }
        if scheme == "file" {
            storage = .tuple(scheme: scheme, registrableDomain: host)
            return
        }
        guard let registrable = Self.registrableDomain(host) else {
            storage = .opaque(precursor: "\(scheme)://\(host)")
            return
        }
        storage = .tuple(scheme: scheme, registrableDomain: registrable)
    }

    init(opaque precursor: String?) {
        storage = .opaque(precursor: precursor)
    }

    var opaque: Bool {
        if case .opaque = storage { return true }
        return false
    }

    var serialize: String {
        switch storage {
        case let .tuple(scheme, domain):
            return "\(scheme)://\(domain)"
        case let .opaque(precursor):
            guard let precursor else { return "opaque" }
            return "\(precursor) opaque"
        }
    }

    var debugString: String {
        serialize
    }

    static func < (lhs: SchemefulSite, rhs: SchemefulSite) -> Bool {
        lhs.serialize < rhs.serialize
    }

    private static let multiLabelSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk", "me.uk", "net.uk", "sch.uk",
        "co.jp", "ne.jp", "or.jp", "ac.jp", "go.jp",
        "com.cn", "net.cn", "org.cn", "gov.cn", "edu.cn", "ac.cn",
        "com.au", "net.au", "org.au", "edu.au", "gov.au",
        "co.nz", "net.nz", "org.nz",
        "co.kr", "or.kr", "ne.kr",
        "com.br", "net.br", "org.br",
        "com.mx", "com.ar", "com.co", "com.pe", "com.ve",
        "co.in", "net.in", "org.in",
        "com.tw", "net.tw", "org.tw", "edu.tw", "gov.tw",
        "com.hk", "net.hk", "org.hk", "edu.hk", "gov.hk",
        "com.sg", "net.sg", "org.sg", "edu.sg", "gov.sg",
        "com.my", "com.ph", "com.vn", "com.id", "com.sa", "com.eg",
        "co.za", "org.za", "net.za",
        "com.tr", "net.tr", "org.tr",
        "com.ru", "net.ru", "org.ru",
        "co.il", "org.il", "ac.il",
        "com.ua", "com.pl", "com.es", "com.pt", "com.gr",
        "co.th", "in.th", "ac.th",
        "co.id", "or.id", "web.id"
    ]

    static func registrableDomain(_ host: String) -> String? {
        if host.hasPrefix("[") { return host }
        let labels = host.split(separator: ".").map(String.init)
        guard !labels.isEmpty else { return nil }
        guard labels.count > 1 else { return host }
        if labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) { return host }
        var suffixLength = 1
        if labels.count >= 3,
           multiLabelSuffixes.contains(labels.suffix(2).joined(separator: ".")) {
            suffixLength = 2
        }
        guard labels.count > suffixLength else { return host }
        return labels.suffix(suffixLength + 1).joined(separator: ".")
    }
}

struct NetworkIsolationKey: Hashable, Comparable {
    let topFrameSite: SchemefulSite?
    let frameSite: SchemefulSite?
    let nonce: UUID?
    let partition: NetworkIsolationPartition

    init(
        topFrameSite: SchemefulSite?,
        frameSite: SchemefulSite? = nil,
        nonce: UUID? = nil,
        partition: NetworkIsolationPartition = .kGeneral
    ) {
        self.topFrameSite = topFrameSite
        self.frameSite = frameSite
        self.nonce = nonce
        self.partition = partition
    }

    init(url: URL) {
        let site = SchemefulSite(url)
        self.init(topFrameSite: site, frameSite: site)
    }

    static let empty = NetworkIsolationKey(topFrameSite: nil, frameSite: nil)

    static func createEmptyWithPartition(_ partition: NetworkIsolationPartition) -> NetworkIsolationKey {
        NetworkIsolationKey(topFrameSite: nil, frameSite: nil, partition: partition)
    }

    var isEmpty: Bool {
        topFrameSite == nil
    }

    var isOpaque: Bool {
        (topFrameSite?.opaque ?? false) || (frameSite?.opaque ?? false) || nonce != nil
    }

    var isTransient: Bool {
        isEmpty || isOpaque
    }

    func createWithNewFrameSite(_ newFrameSite: SchemefulSite) -> NetworkIsolationKey {
        NetworkIsolationKey(
            topFrameSite: topFrameSite,
            frameSite: newFrameSite,
            nonce: nonce,
            partition: partition
        )
    }

    func toCacheKeyString() -> String? {
        guard !isTransient, let topFrameSite else { return nil }
        let resolvedFrameSite = frameSite ?? topFrameSite
        let partitionSuffix = partition == .kGeneral ? "" : " \(partition.cacheKeyString)"
        return "\(topFrameSite.serialize) \(resolvedFrameSite.serialize)\(partitionSuffix)"
    }

    var cachePartitionKey: String {
        if let cacheKey = toCacheKeyString() { return cacheKey }
        return debugString
    }

    var debugString: String {
        let partitionSuffix = partition == .kGeneral ? "" : " (\(partition.cacheKeyString))"
        guard let topFrameSite else { return "null null\(partitionSuffix)" }
        let resolvedFrameSite = frameSite ?? topFrameSite
        let nonceSuffix = nonce.map { " (with nonce \($0.uuidString))" } ?? ""
        return "\(topFrameSite.debugString) \(resolvedFrameSite.debugString)\(partitionSuffix)\(nonceSuffix)"
    }

    static func < (lhs: NetworkIsolationKey, rhs: NetworkIsolationKey) -> Bool {
        lhs.cachePartitionKey < rhs.cachePartitionKey
    }
}
