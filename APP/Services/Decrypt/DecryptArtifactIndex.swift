import Foundation
import CryptoKit

struct DecryptContext: Sendable {
    var bundleIdentifier: String = ""
    var appName: String = ""
    var shortVersion: String = ""
    var versionId: String?
    var accountKey: String = ""
    var accountLabel: String?
    var isTestFlight: Bool = false

    static let empty = DecryptContext()
}

struct DecryptIdentity: Equatable {
    var bundleIdentifier: String
    var appName: String
    var shortVersion: String
    var buildVersion: String
    var versionId: String?
    var accountKey: String
    var accountLabel: String?
    var isTestFlight: Bool
    var sourceName: String
    var licenseDigest: String

    var versionLabel: String {
        if shortVersion.isEmpty { return buildVersion }
        if buildVersion.isEmpty || buildVersion == shortVersion { return shortVersion }
        return "\(shortVersion) (\(buildVersion))"
    }
}

struct DecryptArtifact: Codable, Identifiable, Equatable {
    var id: UUID
    var bundleIdentifier: String
    var appName: String
    var shortVersion: String
    var buildVersion: String
    var versionId: String?
    var accountKey: String
    var accountLabel: String?
    var isTestFlight: Bool
    var outputName: String
    var sourceName: String
    var createdAt: Date
    var licenseDigest: String
    var sourceFingerprint: String
    var entryCount: Int
    var decryptedCount: Int
    var reusedCount: Int
    var failedCount: Int
    var outputBytes: Int64

    var partial: Bool { failedCount > 0 || outputName.contains("-PARTIAL") }

    var versionLabel: String {
        if shortVersion.isEmpty { return buildVersion }
        if buildVersion.isEmpty || buildVersion == shortVersion { return shortVersion }
        return "\(shortVersion) (\(buildVersion))"
    }

    init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        appName: String,
        shortVersion: String,
        buildVersion: String,
        versionId: String?,
        accountKey: String,
        accountLabel: String?,
        isTestFlight: Bool,
        outputName: String,
        sourceName: String,
        createdAt: Date = Date(),
        licenseDigest: String,
        sourceFingerprint: String,
        entryCount: Int,
        decryptedCount: Int,
        reusedCount: Int,
        failedCount: Int,
        outputBytes: Int64
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.versionId = versionId
        self.accountKey = accountKey
        self.accountLabel = accountLabel
        self.isTestFlight = isTestFlight
        self.outputName = outputName
        self.sourceName = sourceName
        self.createdAt = createdAt
        self.licenseDigest = licenseDigest
        self.sourceFingerprint = sourceFingerprint
        self.entryCount = entryCount
        self.decryptedCount = decryptedCount
        self.reusedCount = reusedCount
        self.failedCount = failedCount
        self.outputBytes = outputBytes
    }

    enum CodingKeys: String, CodingKey {
        case id, bundleIdentifier, appName, shortVersion, buildVersion, versionId
        case accountKey, accountLabel, isTestFlight, outputName, sourceName, createdAt
        case licenseDigest, sourceFingerprint, entryCount, decryptedCount, reusedCount
        case failedCount, outputBytes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        bundleIdentifier = (try? container.decode(String.self, forKey: .bundleIdentifier)) ?? ""
        appName = (try? container.decode(String.self, forKey: .appName)) ?? ""
        shortVersion = (try? container.decode(String.self, forKey: .shortVersion)) ?? ""
        buildVersion = (try? container.decode(String.self, forKey: .buildVersion)) ?? ""
        versionId = try? container.decode(String.self, forKey: .versionId)
        accountKey = (try? container.decode(String.self, forKey: .accountKey)) ?? ""
        accountLabel = try? container.decode(String.self, forKey: .accountLabel)
        isTestFlight = (try? container.decode(Bool.self, forKey: .isTestFlight)) ?? false
        outputName = (try? container.decode(String.self, forKey: .outputName)) ?? ""
        sourceName = (try? container.decode(String.self, forKey: .sourceName)) ?? ""
        createdAt = (try? container.decode(Date.self, forKey: .createdAt)) ?? .distantPast
        licenseDigest = (try? container.decode(String.self, forKey: .licenseDigest)) ?? ""
        sourceFingerprint = (try? container.decode(String.self, forKey: .sourceFingerprint)) ?? ""
        entryCount = (try? container.decode(Int.self, forKey: .entryCount)) ?? 0
        decryptedCount = (try? container.decode(Int.self, forKey: .decryptedCount)) ?? 0
        reusedCount = (try? container.decode(Int.self, forKey: .reusedCount)) ?? 0
        failedCount = (try? container.decode(Int.self, forKey: .failedCount)) ?? 0
        outputBytes = (try? container.decode(Int64.self, forKey: .outputBytes)) ?? 0
    }
}

enum DecryptArtifactIndex {
    static let schema = 2
    static let fileName = "decrypt-index.json"

    private static let lock = NSLock()

    private struct File: Codable {
        var schema: Int
        var artifacts: [DecryptArtifact]
    }

    static func url(in directory: URL) -> URL {
        directory.appendingPathComponent(fileName)
    }

    static func load(in directory: URL) -> [DecryptArtifact] {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked(in: directory)
    }

    static func save(_ artifacts: [DecryptArtifact], in directory: URL) {
        lock.lock()
        defer { lock.unlock() }
        saveLocked(artifacts, in: directory)
    }

    @discardableResult
    static func upsert(_ artifact: DecryptArtifact, in directory: URL) -> [DecryptArtifact] {
        lock.lock()
        defer { lock.unlock() }
        var artifacts = loadLocked(in: directory)
        artifacts.removeAll { $0.outputName == artifact.outputName }
        artifacts.append(artifact)
        saveLocked(artifacts, in: directory)
        return artifacts
    }

    static func remove(outputName: String, in directory: URL) {
        lock.lock()
        defer { lock.unlock() }
        var artifacts = loadLocked(in: directory)
        let before = artifacts.count
        artifacts.removeAll { $0.outputName == outputName }
        if artifacts.count != before { saveLocked(artifacts, in: directory) }
    }

    /// Keeps a renamed file's license lineage alive: without this the record points at
    /// the old name, the next prune drops it, and the same app re-decrypts from scratch.
    static func rename(outputName oldName: String, to newName: String, in directory: URL) {
        guard oldName != newName, !newName.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var artifacts = loadLocked(in: directory)
        var changed = false
        for index in artifacts.indices where artifacts[index].outputName == oldName {
            artifacts[index].outputName = newName
            changed = true
        }
        if changed { saveLocked(artifacts, in: directory) }
    }

    @discardableResult
    static func prune(in directory: URL) -> [DecryptArtifact] {
        lock.lock()
        defer { lock.unlock() }
        let artifacts = loadLocked(in: directory)
        let manager = FileManager.default
        var seen = Set<String>()
        var kept: [DecryptArtifact] = []
        kept.reserveCapacity(artifacts.count)
        for artifact in artifacts.sorted(by: { $0.createdAt > $1.createdAt }) {
            guard !artifact.outputName.isEmpty, seen.insert(artifact.outputName).inserted else { continue }
            let path = directory.appendingPathComponent(artifact.outputName).path
            guard manager.fileExists(atPath: path) else { continue }
            kept.append(artifact)
        }
        if kept.count != artifacts.count { saveLocked(kept, in: directory) }
        return kept
    }

    static func ranked(
        _ artifacts: [DecryptArtifact],
        for identity: DecryptIdentity,
        in directory: URL
    ) -> [(artifact: DecryptArtifact, score: Int)] {
        let manager = FileManager.default
        var seen = Set<String>()
        var scored: [(artifact: DecryptArtifact, score: Int)] = []
        for artifact in artifacts.sorted(by: { $0.createdAt > $1.createdAt }) {
            guard !artifact.outputName.isEmpty, seen.insert(artifact.outputName).inserted else { continue }
            guard artifact.bundleIdentifier.isEmpty || artifact.bundleIdentifier == identity.bundleIdentifier else { continue }
            guard manager.fileExists(atPath: directory.appendingPathComponent(artifact.outputName).path) else { continue }
            scored.append((artifact, score(artifact, identity)))
        }
        return scored.sorted { left, right in
            if left.score != right.score { return left.score < right.score }
            return left.artifact.createdAt > right.artifact.createdAt
        }
    }

    static func exactOutput(
        for identity: DecryptIdentity,
        in directory: URL
    ) -> (url: URL, artifact: DecryptArtifact)? {
        for candidate in ranked(load(in: directory), for: identity, in: directory) {
            guard !candidate.artifact.partial else { continue }
            guard isExact(candidate.artifact, identity) else { continue }
            let url = directory.appendingPathComponent(candidate.artifact.outputName)
            guard isCompleteIPA(url) else { continue }
            return (url, candidate.artifact)
        }
        return nil
    }

    static func isExact(_ artifact: DecryptArtifact, _ identity: DecryptIdentity) -> Bool {
        guard !artifact.shortVersion.isEmpty, artifact.shortVersion == identity.shortVersion else { return false }
        guard !artifact.buildVersion.isEmpty, !identity.buildVersion.isEmpty else { return true }
        return artifact.buildVersion == identity.buildVersion
    }

    private static func score(_ artifact: DecryptArtifact, _ identity: DecryptIdentity) -> Int {
        let exact = isExact(artifact, identity)
        let sameAccount = !artifact.accountKey.isEmpty && artifact.accountKey == identity.accountKey
        let sameLicense = !artifact.licenseDigest.isEmpty && artifact.licenseDigest == identity.licenseDigest
        let distance = versionDistance(artifact, identity)

        var value: Int
        if sameLicense && exact {
            value = 0
        } else if sameLicense {
            value = 1 + distance
        } else if exact && sameAccount {
            value = 4
        } else if exact {
            value = 6
        } else if sameAccount {
            value = 10 + distance
        } else {
            value = 20 + distance
        }
        if artifact.partial { value += 100 }
        if artifact.isTestFlight != identity.isTestFlight { value += 3 }
        return value
    }

    private static func versionDistance(_ artifact: DecryptArtifact, _ identity: DecryptIdentity) -> Int {
        guard !artifact.shortVersion.isEmpty, !identity.shortVersion.isEmpty else { return 30 }
        let result = compareVersion(artifact.shortVersion, identity.shortVersion)
        if result == 0 { return 0 }
        return result < 0 ? 1 : 40
    }

    static func compareVersion(_ left: String, _ right: String) -> Int {
        let lhs = left.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        let rhs = right.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b { return a < b ? -1 : 1 }
        }
        return 0
    }

    static func isCompleteIPA(_ url: URL) -> Bool {
        guard let reader = ZipReader(url: url) else { return false }
        var hasPayload = false
        var hasInfo = false
        for entry in reader.entries {
            let parts = entry.filename.split(separator: "/")
            guard parts.count >= 3, parts[0] == "Payload", parts[1].hasSuffix(".app") else { continue }
            hasPayload = true
            if parts.count == 3, parts[2] == "Info.plist" { hasInfo = true }
        }
        return hasPayload && hasInfo
    }

    static func accountKey(email: String, dsid: String) -> String {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty || !dsid.isEmpty else { return "" }
        let digest = SHA256.hash(data: Data((trimmed + "|" + dsid).utf8))
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    static func accountLabel(email: String) -> String? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = trimmed.firstIndex(of: "@"), at != trimmed.startIndex else { return trimmed.isEmpty ? nil : trimmed }
        let head = trimmed[trimmed.startIndex]
        let domain = trimmed[trimmed.index(after: at)...]
        return "\(head)***@\(domain)"
    }

    static func fingerprint(of entries: [IncrementalPackager.EntryInfo]) -> String {
        var hasher = SHA256()
        for entry in entries.sorted(by: { $0.path < $1.path }) {
            hasher.update(data: Data("\(entry.path)|\(entry.crc32)|\(entry.uncompressedSize)\n".utf8))
        }
        return hasher.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func digest(of data: Data) -> String {
        SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private static func loadLocked(in directory: URL) -> [DecryptArtifact] {
        let path = url(in: directory)
        guard let data = try? Data(contentsOf: path),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.artifacts
    }

    private static func saveLocked(_ artifacts: [DecryptArtifact], in directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = File(schema: schema, artifacts: artifacts)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        try? data.write(to: url(in: directory), options: .atomic)
    }
}

enum DecryptLicenseReader {
    static func digest(for ipaURL: URL, bundleName: String, executable: String) -> String {
        guard let reader = ZipReader(url: ipaURL) else { return "" }
        let base = "Payload/\(bundleName)"
        let manifestPath = base + "/SC_Info/Manifest.plist"
        if let manifestData = reader.data(named: manifestPath),
           let plist = try? PropertyListSerialization.propertyList(from: manifestData, format: nil) as? [String: Any],
           let paths = plist["SinfPaths"] as? [String],
           let first = paths.first,
           let data = reader.data(named: base + "/" + first) {
            return DecryptArtifactIndex.digest(of: data)
        }
        if !executable.isEmpty,
           let data = reader.data(named: base + "/SC_Info/\(executable).sinf") {
            return DecryptArtifactIndex.digest(of: data)
        }
        if let entry = reader.entries.first(where: {
            $0.filename.hasPrefix(base + "/SC_Info/") && $0.filename.hasSuffix(".sinf")
        }), let data = reader.data(for: entry) {
            return DecryptArtifactIndex.digest(of: data)
        }
        return ""
    }
}

enum DecryptIdentityResolver {
    static func resolve(ipaURL: URL, context: DecryptContext?) -> DecryptIdentity {
        let context = context ?? .empty
        var bundleIdentifier = context.bundleIdentifier
        var appName = context.appName
        var shortVersion = context.shortVersion
        var buildVersion = ""
        var executable = ""
        var bundleName = ""

        if let reader = ZipReader(url: ipaURL) {
            if let entry = reader.entries.first(where: {
                let parts = $0.filename.split(separator: "/")
                return parts.count == 3 && parts[0] == "Payload" && parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
            }) {
                bundleName = String(entry.filename.split(separator: "/")[1])
                if let data = reader.data(for: entry),
                   let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    if bundleIdentifier.isEmpty { bundleIdentifier = info["CFBundleIdentifier"] as? String ?? "" }
                    if shortVersion.isEmpty { shortVersion = info["CFBundleShortVersionString"] as? String ?? "" }
                    buildVersion = info["CFBundleVersion"] as? String ?? ""
                    executable = info["CFBundleExecutable"] as? String ?? ""
                    if appName.isEmpty {
                        appName = (info["CFBundleDisplayName"] as? String)
                            ?? (info["CFBundleName"] as? String)
                            ?? ""
                    }
                }
            }
        }

        if appName.isEmpty {
            appName = ipaURL.deletingPathExtension().lastPathComponent
        }

        let digest = bundleName.isEmpty
            ? ""
            : DecryptLicenseReader.digest(for: ipaURL, bundleName: bundleName, executable: executable)

        return DecryptIdentity(
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            shortVersion: shortVersion,
            buildVersion: buildVersion,
            versionId: context.versionId,
            accountKey: context.accountKey,
            accountLabel: context.accountLabel,
            isTestFlight: context.isTestFlight,
            sourceName: ipaURL.lastPathComponent,
            licenseDigest: digest
        )
    }
}
