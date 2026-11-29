import Foundation

enum MachOScanner {
    struct Info {
        let isEncrypted: Bool
    }

    static func scan(fileURL: URL) -> [Info] {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return [] }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4), header.count == 4 else { return [] }
        let magic = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        if magic == 0xFEEDFACF || magic == 0xFEEDFACE {
            return [Info(isEncrypted: false)]
        }
        return []
    }
}

let arguments = CommandLine.arguments
guard arguments.count >= 5 else {
    FileHandle.standardError.write(Data("usage: reusetest <new.ipa> <decryptedDir> <workRoot> <output.ipa>\n".utf8))
    exit(2)
}

let newIPA = URL(fileURLWithPath: arguments[1])
let decryptedDir = URL(fileURLWithPath: arguments[2], isDirectory: true)
let workRoot = URL(fileURLWithPath: arguments[3], isDirectory: true)
let output = URL(fileURLWithPath: arguments[4])

guard let plan = DecryptReuse.plan(for: newIPA, decryptedDir: decryptedDir) else {
    FileHandle.standardError.write(Data("no plan\n".utf8))
    exit(1)
}

let expected: Set<String> = ["Payload/App.app/Info.plist", "Payload/App.app/Assets.car"]
guard plan.unchanged == expected else {
    FileHandle.standardError.write(Data("unexpected unchanged: \(plan.unchanged.sorted())\n".utf8))
    exit(1)
}

let reusable = DecryptReuse.packableReuse(plan: plan, workRoot: workRoot)
guard reusable == expected else {
    FileHandle.standardError.write(Data("unexpected reusable: \(reusable.sorted())\n".utf8))
    exit(1)
}

try IncrementalPackager.pack(
    workRoot: workRoot,
    baseIPA: plan.previousDecrypted,
    unchanged: reusable,
    output: output
) { _ in }

print("plan ok: \(plan.unchanged.count) unchanged, packed to \(output.lastPathComponent)")
