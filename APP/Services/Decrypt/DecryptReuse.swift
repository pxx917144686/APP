import Foundation
import ZIPFoundation

enum DecryptReuse {
    struct SourceEntry: Codable {
        let path: String
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32?
        let method: UInt16

        init(path: String, crc32: UInt32, compressedSize: UInt32,
             uncompressedSize: UInt32?, method: UInt16) {
            self.path = path
            self.crc32 = crc32
            self.compressedSize = compressedSize
            self.uncompressedSize = uncompressedSize
            self.method = method
        }
    }

    struct SourceManifest: Codable {
        let schema: Int
        let stem: String
        let entries: [SourceEntry]
    }

    struct Plan {
        let base: URL
        let artifact: DecryptArtifact?
        let unchanged: Set<String>
        let exact: Bool
        let rollbackFrom: String?
        let licenseMatched: Bool

        var baseName: String { base.lastPathComponent }

        var summary: String {
            var parts: [String] = []
            if licenseMatched { parts.append("license") }
            if exact {
                parts.append("exact")
            } else if let rollbackFrom, !rollbackFrom.isEmpty {
                parts.append("rollback \(rollbackFrom) → \(artifact?.shortVersion ?? "")")
            } else {
                parts.append("previous")
            }
            parts.append("\(unchanged.count) unchanged")
            return parts.joined(separator: "  ")
        }
    }

    static func plan(for ipaURL: URL, decryptedDir: URL, identity: DecryptIdentity) -> Plan? {
        guard let current = try? IncrementalPackager.entries(of: ipaURL), !current.isEmpty else {
            return nil
        }
        let currentMap = Dictionary(current.map { ($0.path, $0) }) { first, _ in first }
        let stem = ipaURL.deletingPathExtension().lastPathComponent
        let excluded: Set<String> = ["\(stem)-decrypted.ipa", "\(stem)-PARTIAL.ipa"]

        var candidates = DecryptArtifactIndex.ranked(
            DecryptArtifactIndex.load(in: decryptedDir),
            for: identity,
            in: decryptedDir
        )
        candidates.append(contentsOf: legacyCandidates(
            in: decryptedDir,
            stem: stem,
            excluded: excluded,
            known: Set(candidates.map { $0.artifact.outputName })
        ))

        for candidate in candidates {
            let artifact = candidate.artifact
            guard !excluded.contains(artifact.outputName) else { continue }
            let baseURL = decryptedDir.appendingPathComponent(artifact.outputName)
            guard DecryptArtifactIndex.isCompleteIPA(baseURL) else { continue }
            guard let previous = previousEntries(for: baseURL, artifact: artifact, decryptedDir: decryptedDir, ipaURL: ipaURL) else {
                continue
            }
            let previousMap = Dictionary(previous.map { ($0.path, $0) }) { first, _ in first }
            guard let decryptedEntries = try? IncrementalPackager.entries(of: baseURL) else { continue }
            let decryptedPaths = Set(decryptedEntries.map(\.path))

            var unchanged: Set<String> = []
            for (path, entry) in currentMap {
                guard !path.hasSuffix("/") else { continue }
                guard let old = previousMap[path],
                      old.crc32 == entry.crc32,
                      old.uncompressedSize == nil || old.uncompressedSize == entry.uncompressedSize,
                      decryptedPaths.contains(path) else { continue }
                unchanged.insert(path)
            }
            guard !unchanged.isEmpty else { continue }

            let exact = DecryptArtifactIndex.isExact(artifact, identity)
            let licenseMatched = !artifact.licenseDigest.isEmpty
                && artifact.licenseDigest == identity.licenseDigest
            return Plan(
                base: baseURL,
                artifact: artifact,
                unchanged: unchanged,
                exact: exact,
                rollbackFrom: exact ? nil : artifact.shortVersion,
                licenseMatched: licenseMatched
            )
        }
        return nil
    }

    static func existingOutput(for identity: DecryptIdentity, in decryptedDir: URL) -> (url: URL, artifact: DecryptArtifact)? {
        DecryptArtifactIndex.exactOutput(for: identity, in: decryptedDir)
    }

    static func applyReuse(plan: Plan, workRoot: URL) -> Int {
        guard let archive = try? Archive(url: plan.base, accessMode: .read, pathEncoding: nil) else { return 0 }
        let fm = FileManager.default
        var replaced = 0

        for path in plan.unchanged {
            let target = workRoot.appendingPathComponent(path)
            guard fm.fileExists(atPath: target.path) else { continue }
            let current = MachOScanner.scan(fileURL: target)
            guard current.contains(where: { $0.isEncrypted }) else { continue }
            guard let entry = archive[path], entry.type == .file else { continue }

            let temp = target.deletingLastPathComponent()
                .appendingPathComponent(".reuse-\(UUID().uuidString)")
            do {
                _ = try archive.extract(entry, to: temp)
                let decrypted = MachOScanner.scan(fileURL: temp)
                guard !decrypted.isEmpty, !decrypted.contains(where: { $0.isEncrypted }) else {
                    try? fm.removeItem(at: temp)
                    continue
                }
                var restored = false
                if (try? fm.replaceItemAt(target, withItemAt: temp)) != nil {
                    restored = true
                } else {
                    let backup = target.deletingLastPathComponent()
                        .appendingPathComponent(".reuse-backup-\(UUID().uuidString)")
                    if (try? fm.moveItem(at: target, to: backup)) != nil {
                        do {
                            try fm.moveItem(at: temp, to: target)
                            restored = true
                        } catch {
                            _ = try? fm.moveItem(at: backup, to: target)
                        }
                    }
                    try? fm.removeItem(at: backup)
                }
                if restored {
                    replaced += 1
                } else {
                    try? fm.removeItem(at: temp)
                }
            } catch {
                try? fm.removeItem(at: temp)
            }
        }
        return replaced
    }

    static func packableReuse(plan: Plan, workRoot: URL) -> Set<String> {
        var result: Set<String> = []
        result.reserveCapacity(plan.unchanged.count)
        for path in plan.unchanged {
            let url = workRoot.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let infos = MachOScanner.scan(fileURL: url)
            if infos.contains(where: { $0.isEncrypted }) { continue }
            result.insert(path)
        }
        return result
    }

    @discardableResult
    static func record(
        identity: DecryptIdentity,
        ipaURL: URL,
        outputURL: URL,
        entryCount: Int,
        decryptedCount: Int,
        reusedCount: Int,
        failedCount: Int,
        decryptedDir: URL
    ) -> DecryptArtifact {
        let entries = (try? IncrementalPackager.entries(of: ipaURL)) ?? []
        let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
        let artifact = DecryptArtifact(
            bundleIdentifier: identity.bundleIdentifier,
            appName: identity.appName,
            shortVersion: identity.shortVersion,
            buildVersion: identity.buildVersion,
            versionId: identity.versionId,
            accountKey: identity.accountKey,
            accountLabel: identity.accountLabel,
            isTestFlight: identity.isTestFlight,
            outputName: outputURL.lastPathComponent,
            sourceName: ipaURL.lastPathComponent,
            licenseDigest: identity.licenseDigest,
            sourceFingerprint: DecryptArtifactIndex.fingerprint(of: entries),
            entryCount: entryCount,
            decryptedCount: decryptedCount,
            reusedCount: reusedCount,
            failedCount: failedCount,
            outputBytes: size
        )
        DecryptArtifactIndex.upsert(artifact, in: decryptedDir)
        writeManifest(for: ipaURL, decryptedDir: decryptedDir)
        return artifact
    }

    static func writeManifest(for ipaURL: URL, decryptedDir: URL) {
        guard let entries = try? IncrementalPackager.entries(of: ipaURL), !entries.isEmpty else { return }
        let stem = ipaURL.deletingPathExtension().lastPathComponent
        let manifest = SourceManifest(
            schema: 1,
            stem: stem,
            entries: entries.map {
                SourceEntry(path: $0.path, crc32: $0.crc32, compressedSize: $0.compressedSize, uncompressedSize: $0.uncompressedSize, method: $0.method)
            }
        )
        let url = decryptedDir.appendingPathComponent("\(stem)-decrypted.source.json")
        guard let data = try? JSONEncoder().encode(manifest) else { return }
        try? data.write(to: url, options: .atomic)
    }

    @discardableResult
    static func reconcile(in decryptedDir: URL) -> [DecryptArtifact] {
        let manager = FileManager.default
        let artifacts = DecryptArtifactIndex.prune(in: decryptedDir)
        let known = Set(artifacts.map(\.outputName))
        let urls = (try? manager.contentsOfDirectory(
            at: decryptedDir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var result = artifacts
        for url in urls where url.pathExtension.lowercased() == "ipa" {
            let name = url.lastPathComponent
            guard !known.contains(name), !name.hasSuffix(".ipa.tmp") else { continue }
            guard DecryptArtifactIndex.isCompleteIPA(url) else { continue }
            let identity = DecryptIdentityResolver.resolve(ipaURL: url, context: nil)
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let entries = (try? IncrementalPackager.entries(of: url)) ?? []
            let artifact = DecryptArtifact(
                bundleIdentifier: identity.bundleIdentifier,
                appName: identity.appName,
                shortVersion: identity.shortVersion,
                buildVersion: identity.buildVersion,
                versionId: nil,
                accountKey: "",
                accountLabel: nil,
                isTestFlight: false,
                outputName: name,
                sourceName: sourceName(for: name),
                createdAt: values?.contentModificationDate ?? .distantPast,
                licenseDigest: identity.licenseDigest,
                sourceFingerprint: DecryptArtifactIndex.fingerprint(of: entries),
                entryCount: entries.count,
                decryptedCount: 0,
                reusedCount: 0,
                failedCount: name.contains("-PARTIAL") ? 1 : 0,
                outputBytes: Int64(values?.fileSize ?? 0)
            )
            result.append(artifact)
        }
        if result.count != artifacts.count {
            DecryptArtifactIndex.save(result, in: decryptedDir)
        }
        return result
    }

    private static func sourceName(for outputName: String) -> String {
        var stem = outputName
        for suffix in ["-decrypted.ipa", "-PARTIAL.ipa"] where stem.hasSuffix(suffix) {
            stem = String(stem.dropLast(suffix.count))
            return stem + ".ipa"
        }
        return stem
    }

    private static func previousEntries(
        for baseURL: URL,
        artifact: DecryptArtifact,
        decryptedDir: URL,
        ipaURL: URL
    ) -> [SourceEntry]? {
        let outputName = baseURL.lastPathComponent
        var stem = outputName
        for suffix in ["-decrypted.ipa", "-PARTIAL.ipa"] where stem.hasSuffix(suffix) {
            stem = String(stem.dropLast(suffix.count))
            break
        }

        let manifestURL = decryptedDir.appendingPathComponent("\(stem)-decrypted.source.json")
        if let data = try? Data(contentsOf: manifestURL),
           let manifest = try? JSONDecoder().decode(SourceManifest.self, from: data),
           !manifest.entries.isEmpty {
            return manifest.entries
        }

        let sibling = decryptedDir.appendingPathComponent(artifact.sourceName)
        if FileManager.default.fileExists(atPath: sibling.path),
           let entries = try? IncrementalPackager.entries(of: sibling), !entries.isEmpty {
            return entries.map {
                SourceEntry(path: $0.path, crc32: $0.crc32, compressedSize: $0.compressedSize, uncompressedSize: $0.uncompressedSize, method: $0.method)
            }
        }

        if let entries = try? IncrementalPackager.entries(of: baseURL), !entries.isEmpty {
            return entries.map {
                SourceEntry(path: $0.path, crc32: $0.crc32, compressedSize: $0.compressedSize, uncompressedSize: $0.uncompressedSize, method: $0.method)
            }
        }
        return nil
    }

    private static func legacyCandidates(
        in decryptedDir: URL,
        stem: String,
        excluded: Set<String>,
        known: Set<String>
    ) -> [(artifact: DecryptArtifact, score: Int)] {
        guard let separator = stem.range(of: "_", options: .backwards), separator.lowerBound > stem.startIndex else {
            return []
        }
        let prefix = String(stem[stem.startIndex..<separator.lowerBound])
        let manager = FileManager.default
        let urls = (try? manager.contentsOfDirectory(
            at: decryptedDir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        return urls.compactMap { url -> (artifact: DecryptArtifact, score: Int)? in
            let name = url.lastPathComponent
            guard !excluded.contains(name), !known.contains(name) else { return nil }
            guard name.hasPrefix(prefix + "_"), name.hasSuffix("-decrypted.ipa") else { return nil }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let artifact = DecryptArtifact(
                bundleIdentifier: "",
                appName: "",
                shortVersion: "",
                buildVersion: "",
                versionId: nil,
                accountKey: "",
                accountLabel: nil,
                isTestFlight: false,
                outputName: name,
                sourceName: sourceName(for: name),
                createdAt: values?.contentModificationDate ?? .distantPast,
                licenseDigest: "",
                sourceFingerprint: "",
                entryCount: 0,
                decryptedCount: 0,
                reusedCount: 0,
                failedCount: 0,
                outputBytes: Int64(values?.fileSize ?? 0)
            )
            return (artifact, 200)
        }
    }
}
