import Foundation
import UIKit

struct AppReleaseAsset: Decodable, Sendable {
    let name: String
    let size: Int64
    let browserDownloadURL: URL

    enum CodingKeys: String, CodingKey {
        case name
        case size
        case browserDownloadURL = "browser_download_url"
    }
}

struct AppRelease: Decodable, Identifiable, Sendable {
    let id: Int
    let tagName: String
    let name: String?
    let body: String?
    let prerelease: Bool
    let draft: Bool
    let htmlURL: URL
    let assets: [AppReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case body
        case prerelease
        case draft
        case assets
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }

    var version: String {
        tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case available(String, URL)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var releases: [AppRelease] = []
    @Published private(set) var lastCheckedAt: Date?

    private let releasesAPI = URL(string: "https://api.github.com/repos/pxx917144686/APP/releases?per_page=30")!
    private let releasesFeed = URL(string: "https://github.com/pxx917144686/APP/releases.atom")!
    private let releasesLatest = URL(string: "https://github.com/pxx917144686/APP/releases/latest")!
    private let releasesPage = URL(string: "https://github.com/pxx917144686/APP/releases")!
    private let lastCheckKey = "APP.update.lastCheckAt"

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var latestRelease: AppRelease? {
        releases.first
    }

    var changelog: [AppRelease] {
        let current = currentVersion
        return Array(releases.prefix { Self.isNewer($0.version, than: current) })
    }

    var ipaAsset: AppReleaseAsset? {
        guard let latest = latestRelease else { return nil }
        return latest.assets.first { $0.name.lowercased().hasSuffix(".ipa") } ?? latest.assets.first
    }

    var hasUpdate: Bool {
        if case .available = state { return true }
        return false
    }

    func check() async {
        guard state != .checking else { return }
        state = .checking

        var request = URLRequest(url: releasesAPI)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("APP/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                state = .failed("no response")
                return
            }
            guard http.statusCode == 200 else {
                if http.statusCode == 403 || http.statusCode == 429 || http.statusCode >= 500 {
                    if await loadReleasesFromFeed() {
                        resolveState()
                        return
                    }
                    state = .failed(
                        NSLocalizedString(
                            "update_rate_limited",
                            value: "GitHub 接口访问受限（HTTP \(http.statusCode)），请稍后重试",
                            comment: ""
                        )
                    )
                    return
                }
                state = .failed("HTTP \(http.statusCode)")
                return
            }

            let list = try JSONDecoder().decode([AppRelease].self, from: data)
            let visible = list.filter { !$0.draft && !$0.prerelease }
            releases = visible
            lastCheckedAt = Date()
            UserDefaults.standard.set(Date(), forKey: lastCheckKey)

            resolveState()
        } catch {
            if await loadReleasesFromFeed() {
                resolveState()
                return
            }
            state = .failed(error.localizedDescription)
        }
    }

    private func resolveState() {
        guard let latest = releases.first else {
            state = .failed("no release found")
            return
        }
        if Self.isNewer(latest.version, than: currentVersion) {
            state = .available(latest.version, latest.htmlURL)
        } else {
            state = .upToDate(latest.version)
        }
    }

    private func loadReleasesFromFeed() async -> Bool {
        guard let tag = await fetchLatestStableTag() else { return false }
        let latestVersion = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        guard !latestVersion.isEmpty else { return false }

        let feedEntries = await fetchFeedEntries()
        let current = currentVersion

        var list: [AppRelease] = feedEntries.compactMap { entry in
            let version = entry.title.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            guard !entry.title.isEmpty, !version.contains("-") else { return nil }
            guard Self.isNewer(version, than: current) else { return nil }
            guard !Self.isNewer(version, than: latestVersion) else { return nil }
            guard let url = URL(string: entry.link) else { return nil }
            return AppRelease(
                id: Self.stableID(entry.title),
                tagName: entry.title,
                name: entry.title,
                body: entry.content,
                prerelease: false,
                draft: false,
                htmlURL: url,
                assets: []
            )
        }

        if !list.contains(where: { $0.version == latestVersion }) {
            let body = feedEntries.first {
                $0.title.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")) == latestVersion
            }?.content
            let url = URL(string: "https://github.com/pxx917144686/APP/releases/tag/\(tag)") ?? releasesPage
            list.insert(
                AppRelease(
                    id: Self.stableID(tag),
                    tagName: tag,
                    name: tag,
                    body: body,
                    prerelease: false,
                    draft: false,
                    htmlURL: url,
                    assets: []
                ),
                at: 0
            )
        }

        guard !list.isEmpty else { return false }
        releases = list.sorted { Self.isNewer($0.version, than: $1.version) }
        lastCheckedAt = Date()
        UserDefaults.standard.set(Date(), forKey: lastCheckKey)
        return true
    }

    private func fetchLatestStableTag() async -> String? {
        var request = URLRequest(url: releasesLatest)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let finalURL = response.url else { return nil }
            let components = finalURL.pathComponents
            guard let index = components.firstIndex(of: "tag"), index + 1 < components.count else { return nil }
            return components[index + 1]
        } catch {
            return nil
        }
    }

    private func fetchFeedEntries() async -> [ReleaseFeedParser.Entry] {
        var request = URLRequest(url: releasesFeed)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            let parser = ReleaseFeedParser()
            let xml = XMLParser(data: data)
            xml.delegate = parser
            guard xml.parse() else { return [] }
            return parser.entries
        } catch {
            return []
        }
    }

    private static func stableID(_ text: String) -> Int {
        var hash = 5381
        for byte in text.utf8 {
            hash = (hash &* 33) &+ Int(byte)
        }
        return hash & 0x7FFF_FFFF
    }

    func autoCheckIfNeeded() async {
        guard state == .idle else { return }
        if let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < 6 * 3600 {
            return
        }
        await check()
        UserDefaults.standard.set(Date(), forKey: lastCheckKey)
        if case .failed = state {
            state = .idle
        }
    }

    func deltaAssets(from: String, to: String) -> (manifest: AppReleaseAsset, blob: AppReleaseAsset)? {
        guard let release = latestRelease, !from.isEmpty, !to.isEmpty else { return nil }
        let base = "delta-\(from)-\(to)"
        guard let manifest = release.assets.first(where: { $0.name == base + ".json" }),
              let blob = release.assets.first(where: { $0.name == base + ".bin" }) else {
            return nil
        }
        return (manifest, blob)
    }

    func openReleasesPage() {
        UIApplication.shared.open(releasesPage)
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            v.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

private final class ReleaseFeedParser: NSObject, XMLParserDelegate {
    struct Entry {
        var title = ""
        var link = ""
        var content = ""
    }

    private(set) var entries: [Entry] = []
    private var current: Entry?
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        buffer = ""
        if elementName == "entry" {
            current = Entry()
        } else if elementName == "link",
                  attributeDict["rel"] == "alternate",
                  let href = attributeDict["href"] {
            current?.link = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let text = String(data: CDATABlock, encoding: .utf8) {
            buffer += text
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard var entry = current else { return }
        switch elementName {
        case "title":
            entry.title = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        case "content":
            entry.content = buffer
        case "entry":
            entries.append(entry)
            current = nil
            return
        default:
            break
        }
        current = entry
    }
}
