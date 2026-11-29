import Foundation
import ZIPFoundation

enum PayloadPatcher {
    struct Outcome {
        let ipaURL: URL
        let patched: Int
        let added: Int
        let reused: Int
    }

    enum PatchError: LocalizedError {
        case schemaUnsupported
        case baseMissing
        case extractFailed
        case invalidPath(String)
        case baseMismatch(String)
        case applyFailed(String)
        case repackFailed
        case notEnoughSpace
        case blobCorrupt

        var errorDescription: String? {
            switch self {
            case .schemaUnsupported: return "补丁清单版本不支持"
            case .baseMissing: return "本地旧安装包不可用"
            case .extractFailed: return "旧安装包解压失败"
            case .invalidPath(let path): return "补丁路径非法 \(path)"
            case .baseMismatch(let path): return "旧版本文件不匹配 \(path)"
            case .applyFailed(let path): return "补丁应用失败 \(path)"
            case .repackFailed: return "安装包重建失败"
            case .notEnoughSpace: return "可用空间不足"
            case .blobCorrupt: return "补丁数据损坏"
            }
        }
    }

    static func run(
        baseIPA: URL,
        manifest: PatchManifest,
        blob: URL,
        targetIPA: URL,
        progress: @escaping (Double) -> Void
    ) throws -> Outcome {
        guard manifest.schema == 1 else { throw PatchError.schemaUnsupported }
        let fm = FileManager.default
        guard fm.fileExists(atPath: baseIPA.path) else { throw PatchError.baseMissing }

        let work = targetIPA.deletingLastPathComponent()
            .appendingPathComponent(".patch-\(UUID().uuidString)", isDirectory: true)
        let baseDir = work.appendingPathComponent("base", isDirectory: true)
        let newDir = work.appendingPathComponent("new", isDirectory: true)
        try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: newDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let free = (try? fm.attributesOfFileSystem(forPath: work.path))?[.systemFreeSize] as? NSNumber
        let expandedPayload = manifest.compression == PatchManifest.Compression.deflate
            ? (manifest.rawBlobSize ?? 0)
            : 0
        guard (free?.int64Value ?? 0) > manifest.baseSize * 3 + expandedPayload else {
            throw PatchError.notEnoughSpace
        }

        let payloadBlob: URL
        if manifest.compression == PatchManifest.Compression.deflate {
            let expanded = work.appendingPathComponent("payload.bin")
            do {
                try FileDelta.Deflate.decompress(file: blob, to: expanded)
            } catch {
                throw PatchError.blobCorrupt
            }
            if let expected = manifest.rawBlobSize {
                let size = ((try? fm.attributesOfItem(atPath: expanded.path))?[.size] as? NSNumber)?.int64Value ?? -1
                guard size == expected else { throw PatchError.blobCorrupt }
            }
            payloadBlob = expanded
        } else {
            payloadBlob = blob
        }

        do {
            try fm.unzipItem(at: baseIPA, to: baseDir)
        } catch {
            throw PatchError.extractFailed
        }
        progress(0.15)
        try Task.checkCancellation()

        var patched = 0
        var added = 0
        var reused = 0
        let total = max(manifest.files.count, 1)

        for (index, item) in manifest.files.enumerated() {
            try Task.checkCancellation()
            let relative = try validate(item.path)
            let baseFile = baseDir.appendingPathComponent(relative)
            let outputFile = newDir.appendingPathComponent(relative)

            switch item.op {
            case PatchManifest.Op.same:
                guard fm.fileExists(atPath: baseFile.path) else {
                    throw PatchError.baseMismatch(item.path)
                }
                let actual = try FileDelta.sha256(file: baseFile)
                guard actual == item.sha256 else { throw PatchError.baseMismatch(item.path) }
                reused += 1
            case PatchManifest.Op.patch:
                guard fm.fileExists(atPath: baseFile.path) else {
                    throw PatchError.baseMismatch(item.path)
                }
                if let expected = item.baseSHA256 {
                    let actual = try FileDelta.sha256(file: baseFile)
                    guard actual == expected else { throw PatchError.baseMismatch(item.path) }
                }
                do {
                    try FileDelta.apply(
                        blob: payloadBlob,
                        offset: item.offset,
                        length: item.length,
                        base: baseFile,
                        output: outputFile,
                        expectedSHA256: item.sha256
                    )
                } catch {
                    throw PatchError.applyFailed(item.path)
                }
                patched += 1
            case PatchManifest.Op.add:
                do {
                    try FileDelta.apply(
                        blob: payloadBlob,
                        offset: item.offset,
                        length: item.length,
                        base: nil,
                        output: outputFile,
                        expectedSHA256: item.sha256
                    )
                } catch {
                    throw PatchError.applyFailed(item.path)
                }
                added += 1
            default:
                throw PatchError.applyFailed(item.path)
            }

            if index % 16 == 0 {
                progress(0.15 + 0.45 * Double(index + 1) / Double(total))
            }
        }
        progress(0.6)
        try Task.checkCancellation()

        try repack(
            manifest: manifest,
            baseDir: baseDir,
            newDir: newDir,
            targetIPA: targetIPA,
            progress: { progress(0.6 + 0.4 * $0) }
        )
        progress(1)

        return Outcome(ipaURL: targetIPA, patched: patched, added: added, reused: reused)
    }

    private static func repack(
        manifest: PatchManifest,
        baseDir: URL,
        newDir: URL,
        targetIPA: URL,
        progress: (Double) -> Void
    ) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: targetIPA.path) {
            try? fm.removeItem(at: targetIPA)
        }

        let archive: Archive
        do {
            archive = try Archive(url: targetIPA, accessMode: .create)
        } catch {
            throw PatchError.repackFailed
        }

        let items = manifest.files.sorted { $0.path < $1.path }

        var directories: Set<String> = []
        for item in items {
            var components = item.path.split(separator: "/").map(String.init)
            guard components.count > 1 else { continue }
            components.removeLast()
            var prefix = ""
            for component in components {
                prefix += component + "/"
                directories.insert(prefix)
            }
        }

        do {
            for directory in directories.sorted() {
                try archive.addEntry(
                    with: directory,
                    type: .directory,
                    uncompressedSize: Int64(0),
                    permissions: 0o755
                ) { _, _ in Data() }
            }

            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                let source = (item.op == PatchManifest.Op.same ? baseDir : newDir)
                    .appendingPathComponent(item.path)

                if item.type == PatchManifest.Kind.symlink {
                    let destination = try fm.destinationOfSymbolicLink(atPath: source.path)
                    let payload = Data(destination.utf8)
                    try archive.addEntry(
                        with: item.path,
                        type: .symlink,
                        uncompressedSize: Int64(payload.count),
                        permissions: item.mode
                    ) { _, _ in payload }
                } else {
                    let attributes = try fm.attributesOfItem(atPath: source.path)
                    let size = (attributes[.size] as? NSNumber)?.int64Value ?? item.size
                    let handle = try FileHandle(forReadingFrom: source)
                    defer { try? handle.close() }
                    try archive.addEntry(
                        with: item.path,
                        type: .file,
                        uncompressedSize: size,
                        permissions: item.mode,
                        compressionMethod: .deflate
                    ) { position, length in
                        try handle.seek(toOffset: UInt64(position))
                        guard let chunk = try handle.read(upToCount: length) else { return Data() }
                        return chunk
                    }
                }

                if index % 8 == 0 {
                    progress(Double(index + 1) / Double(max(items.count, 1)))
                }
            }
        } catch {
            throw PatchError.repackFailed
        }
        progress(1)
    }

    private static func validate(_ path: String) throws -> String {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains(".."),
              !path.contains("\\") else {
            throw PatchError.invalidPath(path)
        }
        return path
    }
}
