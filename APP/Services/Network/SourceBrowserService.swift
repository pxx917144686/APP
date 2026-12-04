import Foundation
import UIKit

struct SourceEntry: Identifiable, Sendable, Codable {
    let path: String
    let name: String
    let isDirectory: Bool
    let size: Int64

    var id: String { path }
}

enum SourceFileKind: String, Sendable, Codable {
    case text
    case image
    case binary
}

struct SourceFile: Sendable, Codable {
    let path: String
    let size: Int64
    let sha: String
    let text: String?
    let imageData: Data?
    let kind: SourceFileKind

    var shortSha: String { String(sha.prefix(7)) }
}

enum SourceBrowserError: LocalizedError {
    case rateLimited
    case notFound
    case http(Int)
    case unexpectedResponse

    var errorDescription: String? {
        switch self {
        case .rateLimited:
            return "source_browser_rate_limited".localized
        case .notFound:
            return "source_browser_not_found".localized
        case .http(let code):
            return "source_browser_load_failed".localized + " (HTTP \(code))"
        case .unexpectedResponse:
            return "source_browser_load_failed".localized
        }
    }
}

@MainActor
final class SourceBrowserService {
    static let shared = SourceBrowserService()

    static let repoOwner = "pxx917144686"
    static let repoName = "APP"
    nonisolated static let defaultRef = "main"
    static let repoWebURL = URL(string: "https://github.com/\(repoOwner)/\(repoName)")!

    static func fileWebURL(path: String, ref: String) -> URL {
        // 仓库里有带空格的路径（如 "App Icon/"）。iOS 17+ 会自动补 %20，
        // iOS 16 的解析器则返回 nil，直接解包会崩，所以这里先做百分号编码
        let encodedRef = ref.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ref
        return URL(string: "\(repoWebURL.absoluteString)/blob/\(encodedRef)/\(encodedPath(path))") ?? repoWebURL
    }

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "ico"
    ]
    private static let codeExtensions: Set<String> = [
        "swift", "js", "ts", "py", "rb", "go", "c", "h", "cpp", "hpp", "m", "mm",
        "kt", "java", "sh", "zsh", "bash", "css", "scss", "html", "yml", "yaml",
        "json", "xml", "plist", "toml", "sql", "wasm"
    ]
    private static let archiveExtensions: Set<String> = ["ipa", "zip", "tar", "gz", "xz", "7z", "dylib", "so", "a"]
    private static let certExtensions: Set<String> = ["key", "pem", "cer", "crt", "der", "p12", "mobileprovision"]

    private let directoryCache = LRUCache<String, [SourceEntry]>(capacity: 40)
    private let fileCache = LRUCache<String, SourceFile>(capacity: 20)
    private var treeCache: [String: [SourceTreeItem]] = [:]

    private let decoder = JSONDecoder()

    func fetchDirectory(_ path: String, ref: String, force: Bool = false) async throws -> [SourceEntry] {
        let key = "\(ref)#\(path)"
        if !force {
            if let cached = directoryCache.value(forKey: key) { return cached }
            if let disk = SourceDiskCache.shared.directory(key, maxAge: 3600) {
                directoryCache[key] = disk
                return disk
            }
        }

        do {
            let tree = try await fetchTree(ref: ref, force: force)
            let entries = Self.entries(from: tree, at: path)
            directoryCache[key] = entries
            SourceDiskCache.shared.setDirectory(key, entries)
            return entries
        } catch {
            if let stale = SourceDiskCache.shared.directory(key, maxAge: 0, ignoreAge: true) {
                return stale
            }
            throw error
        }
    }

    func fetchFile(_ path: String, ref: String, force: Bool = false) async throws -> SourceFile {
        let key = "\(ref)#\(path)"
        if !force {
            if let cached = fileCache.value(forKey: key) { return cached }
            if let disk = SourceDiskCache.shared.file(key, maxAge: 7 * 24 * 3600) {
                fileCache[key] = disk
                return disk
            }
        }

        do {
            let data = try await fetchRaw(path: path, ref: ref)
            let size = Int64(data.count)
            let ext = (path as NSString).pathExtension.lowercased()
            let sha = await self.sha(for: path, ref: ref)
            let file: SourceFile

            if Self.imageExtensions.contains(ext), UIImage(data: data) != nil {
                file = SourceFile(path: path, size: size, sha: sha,
                                  text: nil, imageData: data, kind: .image)
            } else if let text = Self.decodeText(data) {
                file = SourceFile(path: path, size: size, sha: sha,
                                  text: text, imageData: nil, kind: .text)
            } else {
                file = SourceFile(path: path, size: size, sha: sha,
                                  text: nil, imageData: nil, kind: .binary)
            }

            fileCache[key] = file
            SourceDiskCache.shared.setFile(key, file)
            return file
        } catch {
            if let stale = SourceDiskCache.shared.file(key, maxAge: 0, ignoreAge: true) {
                return stale
            }
            throw error
        }
    }

    func invalidateDirectory(_ path: String, ref: String) {
        directoryCache.removeValue(forKey: "\(ref)#\(path)")
    }

    func formattedSize(_ size: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    func icon(for entry: SourceEntry) -> String {
        if entry.isDirectory { return "folder.fill" }
        return Self.icon(forFileExtension: (entry.path as NSString).pathExtension)
    }

    static func icon(forFileExtension ext: String) -> String {
        let lower = ext.lowercased()
        if imageExtensions.contains(lower) { return "photo" }
        if codeExtensions.contains(lower) { return "curlybraces" }
        if archiveExtensions.contains(lower) { return "archivebox" }
        if certExtensions.contains(lower) { return "key.fill" }
        if lower == "md" || lower == "txt" || lower == "log" { return "doc.plaintext" }
        if lower == "strings" { return "globe" }
        if lower == "pdf" { return "doc.richtext" }
        return "doc.text"
    }

    static func decodeText(_ data: Data) -> String? {
        guard !data.isEmpty, data.firstIndex(of: 0) == nil else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private func sha(for path: String, ref: String) async -> String {
        if let tree = treeCache[ref], let item = tree.first(where: { $0.path == path }) {
            return item.sha ?? ""
        }
        if let disk = SourceDiskCache.shared.tree(ref, maxAge: 0, ignoreAge: true),
           let item = disk.first(where: { $0.path == path }) {
            return item.sha ?? ""
        }
        return ""
    }

    private func fetchTree(ref: String, force: Bool) async throws -> [SourceTreeItem] {
        if !force, let cached = treeCache[ref] { return cached }

        do {
            let url = Self.apiURL("git/trees/\(Self.encodedPath(ref))", query: [
                URLQueryItem(name: "recursive", value: "1")
            ])
            let data = try await apiRequest(url)
            let response = try decoder.decode(GitHubTreeResponse.self, from: data)
            let items = response.tree.map {
                SourceTreeItem(path: $0.path, type: $0.type, size: $0.size, sha: $0.sha)
            }
            treeCache[ref] = items
            SourceDiskCache.shared.setTree(ref, items)
            return items
        } catch {
            if let stale = SourceDiskCache.shared.tree(ref, maxAge: 0, ignoreAge: true) {
                treeCache[ref] = stale
                return stale
            }
            throw error
        }
    }

    private func fetchRaw(path: String, ref: String) async throws -> Data {
        let encoded = Self.encodedPath(path)
        let encodedRef = ref.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ref
        let url = URL(string: "https://raw.githubusercontent.com/\(Self.repoOwner)/\(Self.repoName)/\(encodedRef)/\(encoded)")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("APP/\(Self.appVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SourceBrowserError.unexpectedResponse
        }
        switch http.statusCode {
        case 200:
            return data
        case 404:
            throw SourceBrowserError.notFound
        case 403, 429:
            throw SourceBrowserError.rateLimited
        case let code:
            throw SourceBrowserError.http(code)
        }
    }

    private func apiRequest(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("APP/\(Self.appVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SourceBrowserError.unexpectedResponse
        }
        switch http.statusCode {
        case 200:
            return data
        case 403, 429:
            throw SourceBrowserError.rateLimited
        case 404:
            throw SourceBrowserError.notFound
        case let code:
            throw SourceBrowserError.http(code)
        }
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private static func entries(from tree: [SourceTreeItem], at path: String) -> [SourceEntry] {
        let prefix = path.isEmpty ? "" : path + "/"
        var children: [String: SourceTreeItem] = [:]

        for item in tree {
            guard item.path.hasPrefix(prefix) else { continue }
            let rest = String(item.path.dropFirst(prefix.count))
            guard !rest.isEmpty else { continue }
            let parts = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
            guard let name = parts.first else { continue }
            let childPath = prefix + name
            let isDir = parts.count > 1 || item.type == "tree"
            if children[childPath] == nil || !isDir {
                children[childPath] = SourceTreeItem(
                    path: childPath,
                    type: isDir ? "tree" : item.type,
                    size: isDir ? nil : item.size,
                    sha: isDir ? nil : item.sha
                )
            }
        }

        return children.values.map {
            SourceEntry(path: $0.path, name: ($0.path as NSString).lastPathComponent,
                        isDirectory: $0.type == "tree", size: Int64($0.size ?? 0))
        }
        .sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private static func encodedPath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true)
            .map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")
    }

    private static func apiURL(_ endpoint: String, query: [URLQueryItem]) -> URL {
        var components = URLComponents(string: "https://api.github.com/repos/\(repoOwner)/\(repoName)")!
        if !endpoint.isEmpty {
            components.path += "/" + endpoint
        }
        components.queryItems = query
        return components.url!
    }
}

struct SourceTreeItem: Sendable, Codable {
    let path: String
    let type: String
    let size: Int?
    let sha: String?
}

private struct GitHubTreeResponse: Decodable {
    let tree: [GitHubTreeItem]
}

private struct GitHubTreeItem: Decodable {
    let path: String
    let type: String
    let size: Int?
    let sha: String?
}

private struct DiskCacheEnvelope: Codable {
    var directories: [String: TimedDirectory] = [:]
    var files: [String: TimedFile] = [:]
    var trees: [String: TimedTree] = [:]
}

private struct TimedDirectory: Codable {
    let value: [SourceEntry]
    let savedAt: Date
}

private struct TimedFile: Codable {
    let value: SourceFile
    let savedAt: Date
}

private struct TimedTree: Codable {
    let value: [SourceTreeItem]
    let savedAt: Date
}

@MainActor
final class SourceDiskCache {
    static let shared = SourceDiskCache()

    private let fileURL: URL
    private var envelope = DiskCacheEnvelope()

    private init() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SourceBrowser", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("cache.json")
        if let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
           let decoded = try? JSONDecoder().decode(DiskCacheEnvelope.self, from: data) {
            envelope = decoded
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func directory(_ key: String, maxAge: TimeInterval, ignoreAge: Bool = false) -> [SourceEntry]? {
        guard let hit = envelope.directories[key], ignoreAge || Date().timeIntervalSince(hit.savedAt) < maxAge else { return nil }
        return hit.value
    }

    func setDirectory(_ key: String, _ value: [SourceEntry]) {
        envelope.directories[key] = TimedDirectory(value: value, savedAt: Date())
        save()
    }

    func file(_ key: String, maxAge: TimeInterval, ignoreAge: Bool = false) -> SourceFile? {
        guard let hit = envelope.files[key], ignoreAge || Date().timeIntervalSince(hit.savedAt) < maxAge else { return nil }
        return hit.value
    }

    func setFile(_ key: String, _ value: SourceFile) {
        if value.imageData?.count ?? 0 > 1_048_576 { return }
        if value.text?.utf8.count ?? 0 > 1_048_576 { return }
        envelope.files[key] = TimedFile(value: value, savedAt: Date())
        save()
    }

    func tree(_ ref: String, maxAge: TimeInterval, ignoreAge: Bool = false) -> [SourceTreeItem]? {
        guard let hit = envelope.trees[ref], ignoreAge || Date().timeIntervalSince(hit.savedAt) < maxAge else { return nil }
        return hit.value
    }

    func setTree(_ ref: String, _ value: [SourceTreeItem]) {
        envelope.trees[ref] = TimedTree(value: value, savedAt: Date())
        save()
    }
}
