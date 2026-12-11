import Foundation

var failures: [String] = []

func check(_ condition: Bool, _ label: String) {
    if condition {
        print("ok   \(label)")
    } else {
        print("FAIL \(label)")
        failures.append(label)
    }
}

func run(_ tool: String, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [tool] + arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    } catch {
        return -1
    }
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory())
let work = root.appendingPathComponent("macho", isDirectory: true)
try? FileManager.default.removeItem(at: work)
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

let source = work.appendingPathComponent("main.c")
try "int main(void){return 3;}\n".write(to: source, atomically: true, encoding: .utf8)
let librarySource = work.appendingPathComponent("inject.c")
try "int injected_symbol(void){return 1;}\n".write(to: librarySource, atomically: true, encoding: .utf8)

let thin = work.appendingPathComponent("thin")
let library = work.appendingPathComponent("libinject.dylib")
check(run("clang", ["-arch", "arm64", "-Wl,-headerpad_max_install_names", "-o", thin.path, source.path]) == 0, "build thin binary")
check(run("clang", ["-arch", "arm64", "-dynamiclib", "-o", library.path, librarySource.path]) == 0, "build dylib")
check(run("codesign", ["-f", "-s", "-", thin.path]) == 0, "adhoc sign thin binary")

do {
    let slices = try MachOToolkit.slices(at: thin)
    check(slices.count == 1, "thin slice count")
    check(slices.first?.architecture == "arm64", "thin architecture")
    check(slices.first?.isSigned == true, "thin is signed")
} catch {
    check(false, "inspect thin: \(error)")
}

do {
    let signature = try MachOToolkit.signature(at: thin)
    check(signature.cdhash.count == 40, "cdhash hex length")
    check(signature.isAdHoc, "adhoc signature has no CMS")
    check(!signature.identifier.isEmpty, "signature identifier present")
} catch {
    check(false, "signature thin: \(error)")
}

let loadPath = "@executable_path/libinject.dylib"
do {
    check(try MachOToolkit.inject(dylib: loadPath, into: thin, weak: true), "inject dylib changed")
    check(try MachOToolkit.linkedLibraries(at: thin).contains(loadPath), "injected dylib listed")
    check(try !MachOToolkit.inject(dylib: loadPath, into: thin, weak: true), "inject is idempotent")
    check(try MachOToolkit.remove(dylib: loadPath, from: thin), "remove dylib changed")
    check(try !MachOToolkit.linkedLibraries(at: thin).contains(loadPath), "removed dylib gone")
} catch {
    check(false, "inject roundtrip: \(error)")
}

do {
    let stripped = try MachOToolkit.stripAllSignatures(at: thin)
    check(stripped >= 1, "strip all signatures")
    var threw = false
    do {
        _ = try MachOToolkit.signature(at: thin)
    } catch MachOToolkitError.noSignature {
        threw = true
    } catch {
        threw = false
    }
    check(threw, "signature removed")
    check(run("codesign", ["-f", "-s", "-", thin.path]) == 0, "resign after strip")
    check(run("codesign", ["-v", thin.path]) == 0, "verify resigned binary")
    check(run(thin.path, []) == 3, "resigned binary runs")
} catch {
    check(false, "strip roundtrip: \(error)")
}

let fat = work.appendingPathComponent("fat")
let fatSource = work.appendingPathComponent("fat.c")
try "int main(void){return 4;}\n".write(to: fatSource, atomically: true, encoding: .utf8)
let arm64 = work.appendingPathComponent("fat_arm64")
let x86 = work.appendingPathComponent("fat_x86_64")
check(run("clang", ["-arch", "arm64", "-Wl,-headerpad_max_install_names", "-o", arm64.path, fatSource.path]) == 0, "build fat arm64")
check(run("clang", ["-arch", "x86_64", "-Wl,-headerpad_max_install_names", "-o", x86.path, fatSource.path]) == 0, "build fat x86_64")
check(run("lipo", ["-create", arm64.path, x86.path, "-output", fat.path]) == 0, "create fat binary")
check(run("codesign", ["-f", "-s", "-", fat.path]) == 0, "adhoc sign fat binary")

do {
    let slices = try MachOToolkit.slices(at: fat)
    check(slices.count == 2, "fat slice count")
    check(slices.contains { $0.architecture == "x86_64" }, "fat has x86_64")
    let target = slices.firstIndex { $0.architecture == "arm64" } ?? 0
    check(try MachOToolkit.stripSignature(at: fat, slice: target), "strip fat slice")
    var strippedSliceThrew = false
    do {
        _ = try MachOToolkit.signature(at: fat, slice: target)
    } catch MachOToolkitError.noSignature {
        strippedSliceThrew = true
    } catch {
        strippedSliceThrew = false
    }
    check(strippedSliceThrew, "fat slice signature removed")
    let other = slices.count - 1 - target
    check((try? MachOToolkit.signature(at: fat, slice: other)) != nil, "fat other slice keeps signature")
    check(run("lipo", ["-info", fat.path]) == 0, "fat still readable")
} catch {
    check(false, "fat rewrite: \(error)")
}

do {
    let hashes = try MachOToolkit.cdhashes(at: fat)
    check(hashes.count >= 1, "cdhash collection")
    let v1 = try TrustCacheBuilder.data(cdhashes: hashes, version: .v1)
    let v2 = try TrustCacheBuilder.data(cdhashes: hashes, version: .v2)
    check(v1.count == 24 + 22 * hashes.count, "trust cache v1 layout")
    check(v2.count == 24 + 24 * hashes.count, "trust cache v2 layout")
    check(v2.prefix(4) == Data([0x02, 0x00, 0x00, 0x00]), "trust cache v2 version field")
    check(TrustCacheBuilder.cdhash(fromHex: hashes[0].map { String(format: "%02x", $0) }.joined()) == hashes[0], "cdhash hex roundtrip")
} catch {
    check(false, "trust cache: \(error)")
}

if failures.isEmpty {
    print("macho harness passed")
    exit(0)
}
print("macho harness failed: \(failures.count) check(s)")
exit(1)
