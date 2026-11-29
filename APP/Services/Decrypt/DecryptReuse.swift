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
        let previousDecrypted: URL
        let unchanged: Set<String>
    }

    static func plan(for ipaURL: URL, decryptedDir: URL) -> Plan? {
        let fm = FileManager.default
        let stem = ipaURL.deletingPathExtension().lastPathComponent
        guard let separator = stem.range(of: "_", options: .backwards), separator.lowerBound > stem.startIndex else {
            return nil
        }
        let prefix = String(stem[stem.startIndex..<separator.lowerBound])
        guard let current = try? IncrementalPackager.entries(of: ipaURL), !current.isEmpty else {
            return nil
        }

        let currentMap = Dictionary(current.map { ($0.path, $0) }) { first, _ in first }
        let candidates = ((try? fm.contentsOfDirectory(
            at: decryptedDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? [])
            .filter {
                let name = $0.lastPathComponent
                return name.hasPrefix(prefix + "_")
                    && name.hasSuffix("-decrypted.ipa")
                    && name != "\(stem)-decrypted.ipa"
            }
            .sorted { left, right in
                let leftDate = (try? left.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rightDate = (try? right.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return leftDate > rightDate
            }

        for candidate in candidates {
            let previousStem = candidate.lastPathComponent
                .replacingOccurrences(of: "-decrypted.ipa", with: "")
            guard !previousStem.isEmpty else { continue }

            let previous: [SourceEntry]
            let manifestURL = decryptedDir.appendingPathComponent("\(previousStem)-decrypted.source.json")
            if let data = try? Data(contentsOf: manifestURL),
               let manifest = try? JSONDecoder().decode(SourceManifest.self, from: data),
               !manifest.entries.isEmpty {
                previous = manifest.entries
            } else {
                let previousIPA = ipaURL.deletingLastPathComponent()
                    .appendingPathComponent("\(previousStem).ipa")
                guard let entries = try? IncrementalPackager.entries(of: previousIPA), !entries.isEmpty else {
                    continue
                }
                previous = entries.map {
                    SourceEntry(path: $0.path, crc32: $0.crc32, compressedSize: $0.compressedSize, uncompressedSize: $0.uncompressedSize, method: $0.method)
                }
            }

            let previousMap = Dictionary(previous.map { ($0.path, $0) }) { first, _ in first }
            guard let decryptedEntries = try? IncrementalPackager.entries(of: candidate) else { continue }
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

            if !unchanged.isEmpty {
                return Plan(previousDecrypted: candidate, unchanged: unchanged)
            }
        }
        return nil
    }

    static func applyReuse(plan: Plan, workRoot: URL) -> Int {
        guard let archive = try? Archive(url: plan.previousDecrypted, accessMode: .read, pathEncoding: nil) else { return 0 }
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
                if (try? fm.replaceItemAt(target, withItemAt: temp)) == nil {
                    try? fm.removeItem(at: target)
                    try fm.moveItem(at: temp, to: target)
                }
                replaced += 1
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
}
