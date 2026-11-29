import Foundation
import CryptoKit

let arguments = CommandLine.arguments
guard arguments.count >= 6 else {
    FileHandle.standardError.write(Data("usage: make-delta <old.ipa> <new.ipa> <from> <to> <outdir> [--no-verify]\n".utf8))
    exit(2)
}

let oldIPA = URL(fileURLWithPath: arguments[1])
let newIPA = URL(fileURLWithPath: arguments[2])
let fromVersion = arguments[3]
let toVersion = arguments[4]
let outputDirectory = URL(fileURLWithPath: arguments[5], isDirectory: true)
let verify = !arguments.contains("--no-verify")

let fm = FileManager.default
try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let scratch = fm.temporaryDirectory.appendingPathComponent("make-delta-\(UUID().uuidString)", isDirectory: true)
let oldRoot = scratch.appendingPathComponent("old", isDirectory: true)
let newRoot = scratch.appendingPathComponent("new", isDirectory: true)
try fm.createDirectory(at: oldRoot, withIntermediateDirectories: true)
try fm.createDirectory(at: newRoot, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: scratch) }

func unzip(_ source: URL, to destination: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    process.arguments = ["-q", "-o", source.path, "-d", destination.path]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw NSError(domain: "make-delta", code: 1, userInfo: [NSLocalizedDescriptionKey: "unzip failed: \(source.lastPathComponent)"])
    }
}

try unzip(oldIPA, to: oldRoot)
try unzip(newIPA, to: newRoot)

struct Item {
    let path: String
    let type: String
    let mode: UInt16
    let size: Int64
    let hash: String
    let baseSize: Int64?
    let baseHash: String?
    let op: String
    let offset: Int64
    let length: Int64
}

func relativePaths(under root: URL) -> [String] {
    guard let enumerator = fm.enumerator(
        at: root,
        includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
        options: [],
        errorHandler: nil
    ) else { return [] }
    var paths: [String] = []
    let prefix = root.standardizedFileURL.path
    for case let url as URL in enumerator {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        if values?.isSymbolicLink != true, values?.isDirectory == true { continue }
        let full = url.standardizedFileURL.path
        guard full.hasPrefix(prefix + "/") else { continue }
        paths.append(String(full.dropFirst(prefix.count + 1)))
    }
    return paths.sorted()
}

func sha256(file url: URL) -> String {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
        hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

func posixMode(_ url: URL) -> UInt16 {
    let attributes = try? fm.attributesOfItem(atPath: url.path)
    return (attributes?[.posixPermissions] as? NSNumber)?.uint16Value ?? 0o644
}

func fileSize(_ url: URL) -> Int64 {
    let attributes = try? fm.attributesOfItem(atPath: url.path)
    return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
}

let blockSize = 4096

enum Op {
    case copy(Int64, Int64)
    case data(Int64, Int64)
}

func weakParts(_ bytes: [UInt8], _ start: Int, _ length: Int) -> (UInt32, UInt32) {
    var a: UInt32 = 0
    var b: UInt32 = 0
    for index in start..<(start + length) {
        a = a &+ UInt32(bytes[index])
        b = b &+ a
    }
    return (a & 0xffff, b & 0xffff)
}

func strong(_ bytes: [UInt8], _ start: Int, _ length: Int) -> UInt64 {
    let digest = SHA256.hash(data: Data(bytes[start..<(start + length)]))
    var value: UInt64 = 0
    var iterator = digest.makeIterator()
    for _ in 0..<8 {
        value = (value << 8) | UInt64(iterator.next() ?? 0)
    }
    return value
}

func makeOps(base: [UInt8], target: [UInt8]) -> [Op] {
    var table: [UInt32: [Int]] = [:]
    table.reserveCapacity(base.count / blockSize + 1)
    if base.count >= blockSize {
        var start = 0
        while start + blockSize <= base.count {
            let (a, b) = weakParts(base, start, blockSize)
            table[(a << 16) | b, default: []].append(start)
            start += blockSize
        }
    }

    var cache: [Int: UInt64] = [:]
    func strongBase(_ start: Int) -> UInt64 {
        if let cached = cache[start] { return cached }
        let value = strong(base, start, blockSize)
        cache[start] = value
        return value
    }

    var ops: [Op] = []
    var literalStart = 0
    var index = 0

    if target.count >= blockSize {
        var (a, b) = weakParts(target, 0, blockSize)
        while index + blockSize <= target.count {
            var matched: Int? = nil
            if let candidates = table[(a << 16) | b], !candidates.isEmpty {
                let wanted = strong(target, index, blockSize)
                for candidate in candidates where strongBase(candidate) == wanted {
                    matched = candidate
                    break
                }
            }

            if let candidate = matched {
                if index > literalStart {
                    ops.append(.data(Int64(literalStart), Int64(index - literalStart)))
                }
                if case .copy(let source, let length)? = ops.last, source + length == Int64(candidate) {
                    ops[ops.count - 1] = .copy(source, length + Int64(blockSize))
                } else {
                    ops.append(.copy(Int64(candidate), Int64(blockSize)))
                }
                index += blockSize
                literalStart = index
                if index + blockSize <= target.count {
                    (a, b) = weakParts(target, index, blockSize)
                }
                continue
            }

            if index + blockSize < target.count {
                let outgoing = UInt32(target[index])
                let incoming = UInt32(target[index + blockSize])
                a = a &- outgoing &+ incoming
                b = b &- UInt32(blockSize) &* outgoing &+ a
            }
            index += 1
        }
    }

    if literalStart < target.count {
        ops.append(.data(Int64(literalStart), Int64(target.count - literalStart)))
    }
    return ops
}

func encode(ops: [Op], target: [UInt8]) -> Data {
    var section = Data()
    FileDelta.Writer.u32(FileDelta.magic, into: &section)
    FileDelta.Writer.varint(Int64(ops.count), into: &section)
    for op in ops {
        switch op {
        case .copy(let source, let length):
            section.append(FileDelta.copyTag)
            FileDelta.Writer.varint(source, into: &section)
            FileDelta.Writer.varint(length, into: &section)
        case .data(let start, let length):
            section.append(FileDelta.dataTag)
            FileDelta.Writer.varint(length, into: &section)
            section.append(contentsOf: target[Int(start)..<Int(start + length)])
        }
    }
    return section
}

let blobURL = outputDirectory.appendingPathComponent("delta-\(fromVersion)-\(toVersion).bin")
let manifestURL = outputDirectory.appendingPathComponent("delta-\(fromVersion)-\(toVersion).json")
try? fm.removeItem(at: blobURL)

guard fm.createFile(atPath: blobURL.path, contents: nil) else {
    FileHandle.standardError.write(Data("cannot create blob\n".utf8))
    exit(1)
}
let blobHandle = try FileHandle(forWritingTo: blobURL)
var blobOffset: Int64 = 0

var items: [Item] = []
let newPaths = relativePaths(under: newRoot)
let oldPaths = Set(relativePaths(under: oldRoot))

for path in newPaths {
    let newURL = newRoot.appendingPathComponent(path)
    let oldURL = oldRoot.appendingPathComponent(path)
    let isLink = (try? newURL.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    let mode = posixMode(newURL)

    if isLink {
        let destination = (try? fm.destinationOfSymbolicLink(atPath: newURL.path)) ?? ""
        let payload = [UInt8](Data(destination.utf8))
        let hash = FileDelta.sha256(data: Data(payload))
        let oldLink = oldPaths.contains(path) ? ((try? fm.destinationOfSymbolicLink(atPath: oldURL.path)) ?? "") : ""
        if oldLink == destination {
            items.append(Item(path: path, type: "symlink", mode: mode, size: Int64(payload.count), hash: hash,
                              baseSize: nil, baseHash: nil, op: "same", offset: 0, length: 0))
            continue
        }
        let section = encode(ops: [.data(0, Int64(payload.count))], target: payload)
        try blobHandle.write(contentsOf: section)
        items.append(Item(path: path, type: "symlink", mode: mode, size: Int64(payload.count), hash: hash,
                          baseSize: nil, baseHash: nil, op: "add", offset: blobOffset, length: Int64(section.count)))
        blobOffset += Int64(section.count)
        continue
    }

    guard let newData = try? Data(contentsOf: newURL, options: .alwaysMapped) else { continue }
    let newBytes = [UInt8](newData)
    let newHash = FileDelta.sha256(data: Data(newBytes))
    let newSize = Int64(newBytes.count)

    var baseBytes: [UInt8]? = nil
    var baseSize: Int64? = nil
    var baseHash: String? = nil

    if oldPaths.contains(path), let oldData = try? Data(contentsOf: oldURL, options: .alwaysMapped) {
        let oldHash = FileDelta.sha256(data: oldData)
        if oldData.count == newBytes.count, oldHash == newHash {
            items.append(Item(path: path, type: "file", mode: mode, size: newSize, hash: newHash,
                              baseSize: newSize, baseHash: oldHash, op: "same", offset: 0, length: 0))
            continue
        }
        baseBytes = [UInt8](oldData)
        baseSize = Int64(oldData.count)
        baseHash = oldHash
    }

    let ops = baseBytes.map { makeOps(base: $0, target: newBytes) } ?? [.data(0, newSize)]
    let section = encode(ops: ops, target: newBytes)

    if verify {
        let outputURL = scratch.appendingPathComponent("verify.out")
        do {
            try FileDelta.apply(section: section, base: baseBytes == nil ? nil : oldURL,
                                output: outputURL, expectedSHA256: newHash)
        } catch {
            FileHandle.standardError.write(Data("verify failed: \(path)\n".utf8))
            exit(1)
        }
        try? fm.removeItem(at: outputURL)
    }

    try blobHandle.write(contentsOf: section)
    items.append(Item(path: path, type: "file", mode: mode, size: newSize, hash: newHash,
                      baseSize: baseSize, baseHash: baseHash,
                      op: baseBytes == nil ? "add" : "patch", offset: blobOffset, length: Int64(section.count)))
    blobOffset += Int64(section.count)

    if items.count % 50 == 0 {
        print("processed \(items.count) files, blob \(blobOffset / 1024) KB")
    }
}

try blobHandle.synchronize()
try blobHandle.close()

let rawBlobSize = blobOffset
let compressedURL = outputDirectory.appendingPathComponent(".delta-\(fromVersion)-\(toVersion).tmp")
try? fm.removeItem(at: compressedURL)
try FileDelta.Deflate.compress(file: blobURL, to: compressedURL)
try? fm.removeItem(at: blobURL)
try fm.moveItem(at: compressedURL, to: blobURL)

let blobHash = sha256(file: blobURL)
let blobSize = fileSize(blobURL)
let manifest = PatchManifest(
    schema: 1,
    from: fromVersion,
    to: toVersion,
    baseSize: fileSize(oldIPA),
    targetSize: fileSize(newIPA),
    blockSize: blockSize,
    blob: blobURL.lastPathComponent,
    blobSize: blobSize,
    blobSHA256: blobHash,
    compression: PatchManifest.Compression.deflate,
    rawBlobSize: rawBlobSize,
    files: items.map {
        PatchManifest.Item(
            path: $0.path,
            op: $0.op,
            type: $0.type,
            mode: $0.mode,
            size: $0.size,
            sha256: $0.hash,
            baseSize: $0.baseSize,
            baseSHA256: $0.baseHash,
            offset: $0.offset,
            length: $0.length
        )
    }
)

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
try encoder.encode(manifest).write(to: manifestURL)

let same = items.filter { $0.op == "same" }.count
let patched = items.filter { $0.op == "patch" }.count
let added = items.filter { $0.op == "add" }.count
let total = items.reduce(Int64(0)) { $0 + $1.size }
print("files \(items.count) | same \(same) | patch \(patched) | add \(added)")
if total > 0 {
    print(String(format: "payload %.1f MB | delta %.2f MB (raw %.2f MB) | %.1f%%",
                 Double(total) / 1048576,
                 Double(blobSize) / 1048576,
                 Double(rawBlobSize) / 1048576,
                 Double(blobSize) * 100 / Double(total)))
}
print("output \(manifestURL.path)")
