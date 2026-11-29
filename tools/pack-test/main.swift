import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 5 else {
    FileHandle.standardError.write(Data("usage: packtest <work-root> <base.ipa> <output.ipa> <unchanged-path>...\n".utf8))
    exit(2)
}

let workRoot = URL(fileURLWithPath: arguments[1], isDirectory: true)
let baseIPA = URL(fileURLWithPath: arguments[2])
let output = URL(fileURLWithPath: arguments[3])
let unchanged = Set(arguments.dropFirst(4))

do {
    try IncrementalPackager.pack(
        workRoot: workRoot,
        baseIPA: baseIPA,
        unchanged: unchanged,
        output: output
    ) { _ in }
    print("packed \(output.path)")
} catch {
    FileHandle.standardError.write(Data("pack failed: \(error)\n".utf8))
    exit(1)
}
