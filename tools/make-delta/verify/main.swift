import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 4 else {
    FileHandle.standardError.write(Data("usage: verify <base.ipa> <delta.json> <expected-tree> <output.ipa>\n".utf8))
    exit(2)
}

let baseIPA = URL(fileURLWithPath: arguments[1])
let manifestURL = URL(fileURLWithPath: arguments[2])
let expectedRoot = URL(fileURLWithPath: arguments[3], isDirectory: true)
let outputIPA = URL(fileURLWithPath: arguments[4])

let manifest = try JSONDecoder().decode(PatchManifest.self, from: Data(contentsOf: manifestURL))
let blobURL = manifestURL.deletingLastPathComponent().appendingPathComponent(manifest.blob)

let outcome = try PayloadPatcher.run(
    baseIPA: baseIPA,
    manifest: manifest,
    blob: blobURL,
    targetIPA: outputIPA
) { _ in }

print("patched \(outcome.patched) | added \(outcome.added) | reused \(outcome.reused)")

let fm = FileManager.default
let unpacked = fm.temporaryDirectory.appendingPathComponent("verify-\(UUID().uuidString)", isDirectory: true)
try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: unpacked) }
try fm.unzipItem(at: outputIPA, to: unpacked)

func files(under root: URL) -> [String] {
    guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [], errorHandler: nil) else { return [] }
    var result: [String] = []
    let prefix = root.standardizedFileURL.path
    for case let url as URL in enumerator {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        if isDirectory { continue }
        let full = url.standardizedFileURL.path
        guard full.hasPrefix(prefix + "/") else { continue }
        result.append(String(full.dropFirst(prefix.count + 1)))
    }
    return result.sorted()
}

let expected = files(under: expectedRoot)
let actual = files(under: unpacked)

guard expected == actual else {
    FileHandle.standardError.write(Data("file list mismatch\nexpected \(expected.count) actual \(actual.count)\n".utf8))
    exit(1)
}

for path in expected {
    let left = try FileDelta.sha256(file: expectedRoot.appendingPathComponent(path))
    let right = try FileDelta.sha256(file: unpacked.appendingPathComponent(path))
    guard left == right else {
        FileHandle.standardError.write(Data("content mismatch: \(path)\n".utf8))
        exit(1)
    }
}

print("verified \(expected.count) files")
