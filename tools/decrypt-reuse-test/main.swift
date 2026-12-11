import Foundation
import CryptoKit
import ZIPFoundation

extension String {
    var localized: String { self }
    func localized(_ arguments: CVarArg...) -> String { self }
}

enum MachOScanner {
    struct Info {
        let cpuType: UInt32
        let isEncrypted: Bool
    }

    static func scan(fileURL: URL) -> [Info] {
        guard let handle = try? FileHandle(forReadingFrom: fileURL),
              let head = try? handle.read(upToCount: 1) else { return [] }
        try? handle.close()
        guard let first = head.first else { return [] }
        
        if first == 0xEC { return [Info(cpuType: 0x0100_000C, isEncrypted: true)] }
        if first == 0xCF { return [Info(cpuType: 0x0100_000C, isEncrypted: false)] }
        return []
    }
}

extension Array where Element == MachOScanner.Info {
    var isEncryptedOnModernArchitectures: Bool {
        let modern = filter { $0.cpuType == 0x0100_000C }
        return (modern.isEmpty ? self : modern).contains { $0.isEncrypted }
    }
}

func expect(_ condition: Bool, _ label: String) {
    if !condition {
        FileHandle.standardError.write(Data("FAIL: \(label)\n".utf8))
        exit(1)
    }
    print("ok  \(label)")
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: reusetest <tmpdir>\n".utf8))
    exit(2)
}

let root = URL(fileURLWithPath: arguments[1], isDirectory: true)
let decDir = root.appendingPathComponent("dec", isDirectory: true)
let src1 = root.appendingPathComponent("com.demo.app_1.0.0.ipa")
let src2 = root.appendingPathComponent("com.demo.app_1.1.0.ipa")
let out1 = decDir.appendingPathComponent("com.demo.app_1.0.0-decrypted.ipa")
let out2 = decDir.appendingPathComponent("com.demo.app_1.1.0-decrypted.ipa")
let altA = decDir.appendingPathComponent("alt-A-decrypted.ipa")
let altB = decDir.appendingPathComponent("alt-B-decrypted.ipa")
let partial = decDir.appendingPathComponent("com.demo.app_1.1.0-PARTIAL.ipa")

func identity(_ source: URL, _ version: String, _ account: String) -> DecryptIdentity {
    DecryptIdentityResolver.resolve(
        ipaURL: source,
        context: DecryptContext(
            bundleIdentifier: "com.demo.app",
            appName: "App",
            shortVersion: version,
            versionId: version == "1.0.0" ? "100" : "110",
            accountKey: account,
            accountLabel: account + "@demo",
            isTestFlight: false
        )
    )
}

try? FileManager.default.removeItem(at: DecryptArtifactIndex.url(in: decDir))

let i1 = identity(src1, "1.0.0", "acctA")
let i2 = identity(src2, "1.1.0", "acctA")
expect(i1.bundleIdentifier == "com.demo.app", "identity reads bundle id")
expect(i1.buildVersion == "10", "identity reads build version")
expect(i1.licenseDigest == DecryptArtifactIndex.digest(of: Data("sinf-v1".utf8)), "identity reads SINF digest")
expect(i1.licenseDigest != i2.licenseDigest, "versions have different license digests")

_ = DecryptReuse.record(
    identity: i1, ipaURL: src1, outputURL: out1,
    entryCount: 3, decryptedCount: 1, reusedCount: 0, failedCount: 0,
    decryptedDir: decDir
)

let rollback = DecryptReuse.plan(for: src2, decryptedDir: decDir, identity: i2)
expect(rollback != nil, "rollback plan exists")
expect(rollback?.base == out1, "rollback uses previous version base")
expect(rollback?.exact == false && rollback?.rollbackFrom == "1.0.0", "rollback metadata")
expect(rollback?.unchanged.count == 2, "rollback keeps exactly two unchanged entries")

let workRoot = root.appendingPathComponent("work", isDirectory: true)
if let rollback {
    let reusable = DecryptReuse.packableReuse(plan: rollback, workRoot: workRoot)
    expect(reusable.count == 2, "packable reuse excludes changed binary")
    let output = root.appendingPathComponent("out.ipa")
    try IncrementalPackager.pack(
        workRoot: workRoot,
        baseIPA: rollback.base,
        unchanged: reusable,
        output: output
    ) { _ in }
    expect(IncrementalPackager.verify(output), "packed archive verifies")
}

_ = DecryptReuse.record(
    identity: i2, ipaURL: src2, outputURL: out2,
    entryCount: 3, decryptedCount: 1, reusedCount: 1, failedCount: 0,
    decryptedDir: decDir
)
expect(DecryptReuse.existingOutput(for: i2, in: decDir)?.url == out2, "exact output found by index")
var unknown = i2
unknown.shortVersion = "9.9.9"
expect(DecryptReuse.existingOutput(for: unknown, in: decDir) == nil, "unknown version has no exact output")
expect(DecryptReuse.plan(for: src2, decryptedDir: decDir, identity: i2)?.base == out1, "destination never used as base")

_ = DecryptReuse.record(
    identity: i2, ipaURL: src2, outputURL: altA,
    entryCount: 3, decryptedCount: 1, reusedCount: 0, failedCount: 0,
    decryptedDir: decDir
)
var mismatched = i2
mismatched.licenseDigest = "not-matching"
_ = DecryptReuse.record(
    identity: mismatched, ipaURL: src2, outputURL: altB,
    entryCount: 3, decryptedCount: 1, reusedCount: 0, failedCount: 0,
    decryptedDir: decDir
)
let sameVersion = DecryptReuse.plan(for: src2, decryptedDir: decDir, identity: i2)
expect(sameVersion?.base == altA, "matching license outranks newer artifact")
let work2 = root.appendingPathComponent("work2", isDirectory: true)
if let sameVersion {
    let replaced = DecryptReuse.applyReuse(plan: sameVersion, workRoot: work2)
    expect(replaced == 1, "encrypted binary replaced by decrypted base")
    expect(DecryptReuse.packableReuse(plan: sameVersion, workRoot: work2).count == 3, "all entries reusable after replacement")
}

DecryptArtifactIndex.save([], in: decDir)
_ = DecryptReuse.record(
    identity: i1, ipaURL: src1, outputURL: out1,
    entryCount: 3, decryptedCount: 1, reusedCount: 0, failedCount: 0,
    decryptedDir: decDir
)
_ = DecryptReuse.record(
    identity: i2, ipaURL: src2, outputURL: partial,
    entryCount: 3, decryptedCount: 1, reusedCount: 0, failedCount: 2,
    decryptedDir: decDir
)
expect(DecryptReuse.plan(for: src2, decryptedDir: decDir, identity: i2)?.base == out1, "partial artifact deprioritized")
expect(DecryptReuse.existingOutput(for: i2, in: decDir) == nil, "partial artifact is not a completed output")

DecryptArtifactIndex.save([], in: decDir)
let legacy = DecryptReuse.plan(for: src2, decryptedDir: decDir, identity: i2)
expect(legacy != nil && legacy!.base != out2, "legacy source manifest fallback")
expect((legacy?.unchanged.count ?? 0) >= 2, "legacy fallback keeps unchanged entries")

_ = DecryptReuse.record(
    identity: i1, ipaURL: src1, outputURL: out1,
    entryCount: 3, decryptedCount: 1, reusedCount: 0, failedCount: 0,
    decryptedDir: decDir
)
_ = DecryptReuse.record(
    identity: i2, ipaURL: src2, outputURL: partial,
    entryCount: 3, decryptedCount: 1, reusedCount: 0, failedCount: 2,
    decryptedDir: decDir
)
let beforePrune = DecryptArtifactIndex.load(in: decDir).count
try? FileManager.default.removeItem(at: partial)
let afterPrune = DecryptArtifactIndex.prune(in: decDir).count
expect(afterPrune == beforePrune - 1, "prune drops missing outputs")

print("all decrypt reuse checks passed")
