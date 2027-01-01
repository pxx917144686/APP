import Foundation

struct VersionSource: Sendable {
    let name: String
    let urlTemplate: String
    let containerKey: String
    let reverse: Bool
}

enum VersionSources {
    static let defaults: [VersionSource] = [
        .init(name: "iosdump",
              urlTemplate: "https://iosdump.apdoilaan.work/history/{id}",
              containerKey: "data", reverse: false),
        .init(name: "Agzy",
              urlTemplate: "https://app.agzy.cn/searchVersion?appid={id}",
              containerKey: "data", reverse: false),
        .init(name: "Timbrd",
              urlTemplate: "https://api.timbrd.com/apple/app-version/index.php?id={id}",
              containerKey: "", reverse: true),
        .init(name: "Bilin",
              urlTemplate: "https://apis.bilin.eu.org/history/{id}",
              containerKey: "data", reverse: false)
    ]

    static func fetch(appID: String) async -> [(version: String, versionId: String, releaseDate: Date?, fileSize: Int64?)] {
        await withTaskGroup(of: [(String, String, Date?, Int64?)].self) { group in
            for source in defaults {
                group.addTask { await fetchOne(appID: appID, source: source) }
            }
            var merged: [(String, String, Date?, Int64?)] = []
            var indexByKey: [String: Int] = [:]
            for await list in group {
                for (version, versionId, date, size) in list {
                    let key = "\(version)|\(versionId)"
                    if let index = indexByKey[key] {
                        if merged[index].2 == nil { merged[index].2 = date }
                        if merged[index].3 == nil { merged[index].3 = size }
                    } else {
                        indexByKey[key] = merged.count
                        merged.append((version, versionId, date, size))
                    }
                }
            }
            return merged
        }
    }

    private static func fetchOne(appID: String, source: VersionSource) async -> [(String, String, Date?, Int64?)] {
        guard let url = URL(string: source.urlTemplate.replacingOccurrences(of: "{id}", with: appID)),
              url.scheme == "https" else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let value: Any? = source.containerKey.isEmpty ? object : (object as? [String: Any])?[source.containerKey]
        guard let records = value as? [[String: Any]] else { return [] }
        let ordered = source.reverse ? Array(records.reversed()) : records
        var out: [(String, String, Date?, Int64?)] = []
        for record in ordered {
            let versionId = firstValue(record, keys: ["external_identifier", "versionid", "versionId"])
            guard !versionId.isEmpty, versionId.allSatisfy({ $0.isASCII && $0.isNumber }) else { continue }
            let version = firstValue(record, keys: ["bundle_version", "version"])
            let createdAt = firstValue(record, keys: ["created_at", "createTime"])
            out.append((version.isEmpty ? "version_unknown".localized : version, versionId, parseDate(createdAt), parseFileSize(record["size"])))
        }
        return out
    }

    private static func parseFileSize(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber {
            let bytes = number.int64Value
            return bytes > 0 ? bytes : nil
        }
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let parts = text.split(separator: " ", omittingEmptySubsequences: true)
        if parts.count == 1, let bytes = Int64(parts[0]) { return bytes > 0 ? bytes : nil }
        guard parts.count >= 2, let number = Double(parts[0]) else { return nil }
        let multiplier: Double
        switch parts[1].uppercased() {
        case "KB", "KIB": multiplier = 1024
        case "MB", "MIB": multiplier = 1024 * 1024
        case "GB", "GIB": multiplier = 1024 * 1024 * 1024
        case "TB", "TIB": multiplier = 1024 * 1024 * 1024 * 1024
        case "B": multiplier = 1
        default: return nil
        }
        let bytes = Int64((number * multiplier).rounded())
        return bytes > 0 ? bytes : nil
    }

    private static func firstValue(_ record: [String: Any], keys: [String]) -> String {
        for key in keys where !plistString(record[key]).isEmpty {
            return plistString(record[key])
        }
        return ""
    }

    private static func parseDate(_ value: String) -> Date? {
        guard !value.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        if let date = ISO8601DateFormatter().date(from: value) { return date }
        return nil
    }
}

final class AppleVersionCatalog: @unchecked Sendable {
    static let shared = AppleVersionCatalog()
    static let failureRetryInterval: TimeInterval = 7 * 24 * 60 * 60

    struct Resolved: Codable {
        var version: String
        var releaseDate: Date?
        var fileSize: Int64? = nil
        var failedAt: Date?
    }

    struct Entry: Codable {
        var ids: [String] = []
        var latestId: String = ""
        var resolved: [String: Resolved] = [:]
        var updatedAt: Date = Date()
    }

    private struct Store: Codable {
        var apps: [String: Entry] = [:]
    }

    private let lock = NSLock()
    private let fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "APP", isDirectory: true)
        .appendingPathComponent("apple-versions.json")
    private var store = Store()
    private var loaded = false

    private init() {}

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(Store.self, from: data) else { return }
        store = decoded
    }

    private func persist() {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(store) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func ids(app: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        return store.apps[app]?.ids ?? []
    }

    func setIds(app: String, ids: [String], latestId: String) {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        var entry = store.apps[app] ?? Entry()
        entry.ids = ids
        entry.latestId = latestId
        entry.updatedAt = Date()
        store.apps[app] = entry
        persist()
    }

    func resolved(app: String, id: String) -> Resolved? {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        return store.apps[app]?.resolved[id]
    }

    func setResolved(app: String, id: String, version: String, releaseDate: Date?, fileSize: Int64? = nil) {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        var entry = store.apps[app] ?? Entry()
        entry.resolved[id] = Resolved(version: version, releaseDate: releaseDate, fileSize: fileSize, failedAt: nil)
        store.apps[app] = entry
        persist()
    }

    func setFailed(app: String, id: String) {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        var entry = store.apps[app] ?? Entry()
        entry.resolved[id] = Resolved(version: "", releaseDate: nil, failedAt: Date())
        store.apps[app] = entry
        persist()
    }
}

struct QimaiVersionRecord: Codable {
    var note: String
    var releaseDate: Date?
}

enum QimaiSigner {
    private static let key = Array("xyz517cda96efgh".utf8)

    static func analysis(values: String, path: String, milliseconds: Int64) -> String {
        let r = milliseconds - 1661224081041
        let payload = Data(values.utf8).base64EncodedString() + "@#" + path + "@#" + String(r) + "@#3"
        let bytes = Array(payload.utf8)
        var output = [UInt8](repeating: 0, count: bytes.count)
        for index in bytes.indices {
            output[index] = bytes[index] ^ key[(index + 10) % key.count]
        }
        return Data(output).base64EncodedString()
    }
}

private actor QimaiClock {
    static let shared = QimaiClock()
    private var offset: Int64?
    private var synct: String?
    private var fetchedAt: Date?
    private let maxAge: TimeInterval = 6 * 60 * 60

    func serverTime() async -> (milliseconds: Int64, cookie: String?) {
        if let offset, let fetchedAt, Date().timeIntervalSince(fetchedAt) < maxAge {
            return (Int64(Date().timeIntervalSince1970 * 1000) + offset, cookieHeader(offset: offset))
        }
        if await refresh(), let offset {
            return (Int64(Date().timeIntervalSince1970 * 1000) + offset, cookieHeader(offset: offset))
        }
        return (Int64(Date().timeIntervalSince1970 * 1000), nil)
    }

    private func cookieHeader(offset: Int64) -> String? {
        guard let synct else { return nil }
        return "synct=\(synct); syncd=\(offset)"
    }

    private func refresh() async -> Bool {
        guard let url = URL(string: "https://www.qimai.cn/") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        guard let (_, urlResponse) = try? await URLSession.shared.data(for: request),
              let response = urlResponse as? HTTPURLResponse else { return false }
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let key = key as? String, let value = value as? String { headers[key] = value }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        guard let value = cookies.first(where: { $0.name == "synct" })?.value,
              let seconds = Double(value) else { return false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        offset = Int64((seconds * 1000).rounded()) - now
        synct = value
        fetchedAt = Date()
        return true
    }
}

enum QimaiVersionNotes {
    static let baseURL = "https://api.qimai.cn"
    static let path = "/app/version"

    private enum FetchResult {
        case records([String: QimaiVersionRecord])
        case blocked
        case failed
    }

    static func records(appID: String, preferredCountries: [String]) async -> [String: QimaiVersionRecord] {
        if let entry = QimaiVersionCatalog.shared.entry(app: appID) {
            let age = Date().timeIntervalSince(entry.updatedAt)
            let limit: TimeInterval = entry.records.isEmpty ? 6 * 60 * 60 : QimaiVersionCatalog.refreshInterval
            if age < limit { return entry.records }
        }
        if QimaiVersionCatalog.shared.networkBlocked() {
            return QimaiVersionCatalog.shared.entry(app: appID)?.records ?? [:]
        }
        var countries: [String] = []
        for candidate in preferredCountries + ["cn", "us"] {
            let code = candidate.lowercased()
            if code.count == 2, !countries.contains(code) {
                countries.append(code)
            }
        }
        var allSucceeded = true
        for code in countries {
            switch await fetch(appID: appID, country: code) {
            case .records(let records):
                if !records.isEmpty {
                    QimaiVersionCatalog.shared.set(app: appID, country: code, records: records)
                    return records
                }
            case .blocked:
                QimaiVersionCatalog.shared.blockNetwork(for: 30 * 60)
                return QimaiVersionCatalog.shared.entry(app: appID)?.records ?? [:]
            case .failed:
                allSucceeded = false
                continue
            }
        }
        if allSucceeded, !countries.isEmpty {
            QimaiVersionCatalog.shared.set(app: appID, country: "", records: [:])
        }
        return QimaiVersionCatalog.shared.entry(app: appID)?.records ?? [:]
    }

    private static func fetch(appID: String, country: String) async -> FetchResult {
        let code = country.lowercased()
        guard code.count == 2 else { return .failed }
        let values = [appID, code].sorted().joined()
        let time = await QimaiClock.shared.serverTime()
        let milliseconds = time.milliseconds
        let analysis = QimaiSigner.analysis(values: values, path: path, milliseconds: milliseconds)
        var components = URLComponents(string: baseURL + path)
        components?.queryItems = [
            URLQueryItem(name: "analysis", value: analysis),
            URLQueryItem(name: "appid", value: appID),
            URLQueryItem(name: "country", value: code)
        ]
        guard let url = components?.url else { return .failed }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.qimai.cn/", forHTTPHeaderField: "Referer")
        request.setValue("https://www.qimai.cn", forHTTPHeaderField: "Origin")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        if let cookie = time.cookie {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .failed }
        let resultCode = (object["code"] as? NSNumber)?.intValue ?? 0
        if resultCode == 10604 || resultCode == 10605 {
            return .blocked
        }
        guard resultCode == 10000,
              let versions = object["version"] as? [[String: Any]] else { return .failed }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy年MM月dd日"
        var out: [String: QimaiVersionRecord] = [:]
        for item in versions {
            guard let version = item["version"] as? String, !version.isEmpty else { continue }
            let note = cleanNote(item["release_note"] as? String)
            let date = formatter.date(from: item["release_time"] as? String ?? "")
            if note.isEmpty, date == nil { continue }
            out[version] = QimaiVersionRecord(note: note, releaseDate: date)
        }
        return .records(out)
    }

    private static func cleanNote(_ raw: String?) -> String {
        guard var text = raw, !text.isEmpty else { return "" }
        text = text.replacingOccurrences(of: "<br />", with: "\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<br/>", with: "\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class QimaiVersionCatalog: @unchecked Sendable {
    static let shared = QimaiVersionCatalog()
    static let refreshInterval: TimeInterval = 24 * 60 * 60

    struct Entry: Codable {
        var country: String = ""
        var records: [String: QimaiVersionRecord] = [:]
        var updatedAt: Date = Date()
    }

    private struct Store: Codable {
        var apps: [String: Entry] = [:]
        var blockedUntil: Date?
    }

    private let lock = NSLock()
    private let fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "APP", isDirectory: true)
        .appendingPathComponent("qimai-versions.json")
    private var store = Store()
    private var loaded = false

    private init() {}

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(Store.self, from: data) else { return }
        store = decoded
    }

    private func persist() {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(store) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func entry(app: String) -> Entry? {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        return store.apps[app]
    }

    func networkBlocked() -> Bool {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        return (store.blockedUntil ?? .distantPast) > Date()
    }

    func blockNetwork(for interval: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        store.blockedUntil = Date().addingTimeInterval(interval)
        persist()
    }

    static func normalizedVersion(_ version: String) -> String {
        let parts = version.split(separator: ".").map(String.init)
        var trimmed = parts
        while trimmed.count > 1, let last = trimmed.last, Int(last) == 0 {
            trimmed.removeLast()
        }
        return trimmed.map { part in Int(part).map(String.init) ?? part }.joined(separator: ".")
    }

    func set(app: String, country: String, records: [String: QimaiVersionRecord]) {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        store.apps[app] = Entry(country: country, records: records, updatedAt: Date())
        store.blockedUntil = nil
        persist()
    }

    func record(app: String, version: String) -> QimaiVersionRecord? {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        guard let records = store.apps[app]?.records else { return nil }
        if let exact = records[version] { return exact }
        let key = QimaiVersionCatalog.normalizedVersion(version)
        return records.first { QimaiVersionCatalog.normalizedVersion($0.key) == key }?.value
    }
}
