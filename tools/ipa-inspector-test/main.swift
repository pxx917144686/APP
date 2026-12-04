import Foundation

// 替身：IPAInspector 链接到的、但宿主上不便编译的应用内代码。
extension String {
    var localized: String { self }
}

final class LRUCache<Key: Hashable, Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Key: Value] = [:]

    init(capacity: Int) {}

    func get(_ key: Key) -> Value? {
        lock.lock(); defer { lock.unlock() }
        return storage[key]
    }

    func put(_ value: Value, forKey key: Key) {
        lock.lock(); defer { lock.unlock() }
        storage[key] = value
    }
}

enum IPAAnalyzer {
    static func analyze(ipaURL: URL, progress: ((String) -> Void)? = nil) throws -> IPADetails {
        throw IPAInspector.InspectionError.noPayload
    }
}

private final class Reports: @unchecked Sendable {
    var all: [IPADetails] = []
    var firstMS: Double = 0
    var cancelAt: Int?
}

private var failures: [String] = []

private func check(_ condition: Bool, _ label: String) {
    if !condition {
        failures.append(label)
        print("FAIL \(label)")
    }
}

private struct Run {
    var reports: [IPADetails] = []
    var error: Error?
    var firstMS: Double = 0
    var totalMS: Double = 0
}

private func collect(_ url: URL, cancelAt: Int? = nil) async -> Run {
    let box = Reports()
    box.cancelAt = cancelAt
    let start = DispatchTime.now().uptimeNanoseconds
    var run = Run()
    do {
        try await IPAInspector.inspect(url: url) { report in
            if box.all.isEmpty {
                box.firstMS = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            }
            box.all.append(report)
            if box.cancelAt == box.all.count {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
    } catch {
        run.error = error
    }
    run.reports = box.all
    run.firstMS = box.firstMS
    run.totalMS = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    return run
}

private func timing(_ name: String, _ run: Run) {
    print(String(format: "%@: %.1f ms to first report, %.1f ms total, %d report(s)",
                 name, run.firstMS, run.totalMS, run.reports.count))
}

private func number(_ table: [String: [String: Any]], _ file: String, _ key: String) -> Int64 {
    (table[file]?[key] as? NSNumber)?.int64Value ?? -1
}

@main
struct InspectorTest {
    static func main() async {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3,
              let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[2])),
              let table = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
            FileHandle.standardError.write(Data("usage: inspecttest <fixtures-dir> <expect.json> [ipa...]\n".utf8))
            exit(2)
        }
        let fixtures = URL(fileURLWithPath: arguments[1], isDirectory: true)

        await testMain(fixtures, table)
        // 取消测试会取消"当前任务"，所以放进独立任务里跑，免得连带取消后面的用例。
        await Task { await testCutShort(fixtures) }.value
        await testResumed(fixtures)
        await testNoMinimumOS(fixtures, table)
        await testPlain(fixtures, table)
        await testNoPayload(fixtures)
        for path in arguments.dropFirst(3) {
            await summarize(URL(fileURLWithPath: path))
        }

        if failures.isEmpty {
            print("inspector test passed")
            exit(0)
        }
        print("\(failures.count) check(s) failed")
        exit(1)
    }

    static func iconBytes(_ table: [String: [String: Any]], _ file: String, _ fixtures: URL) -> Data? {
        guard let name = table[file]?["icon"] as? String else { return nil }
        return try? Data(contentsOf: fixtures.appendingPathComponent(name))
    }

    static func testMain(_ fixtures: URL, _ table: [String: [String: Any]]) async {
        let url = fixtures.appendingPathComponent("main.ipa")
        let run = await collect(url)
        timing("main.ipa", run)
        check(run.error == nil, "main: no error (\(String(describing: run.error)))")
        guard let first = run.reports.first, let last = run.reports.last else {
            check(false, "main: reports emitted")
            return
        }

        check(first.name == "Display App", "main: display name wins over bundle and directory")
        check(first.bundleIdentifier == "com.example.app", "main: bundle identifier")
        check(first.version == "1.2.3" && first.buildNumber == "456", "main: version and build")
        check(first.minimumOS == "16.0", "main: minimum OS from Info.plist")
        check(first.deviceFamilies == ["iPhone", "iPad"], "main: device families")
        check(first.fileCount == Int(number(table, "main.ipa", "fileCount")), "main: file count")
        check(first.totalSize == number(table, "main.ipa", "totalSize"), "main: unpacked size")
        check(first.ipaSize == number(table, "main.ipa", "ipaSize"), "main: ipa size")
        check(first.iconPNG == iconBytes(table, "main.ipa", fixtures), "main: largest icon is picked")
        check(first.teamIdentifier == "TEAM1234", "main: team identifier")
        check(first.profileName == "Synthetic Profile", "main: profile name")
        check(first.provisionedDevices == 2, "main: provisioned devices")
        check(first.profileExpiry.map { Calendar.current.component(.year, from: $0) } == 2027, "main: profile expiry")
        check(first.entitlements.map(\.key) == ["com.apple.security.application-groups", "get-task-allow", "team-identifier"],
              "main: entitlements sorted by key")
        check(first.entitlements.map(\.value) == ["group.com.example", "0", "TEAM1234"], "main: entitlement values")
        check(first.entitlements.map(\.isHighlighted) == [true, true, true], "main: highlighted entitlements")
        check(first.hasSCInfo, "main: SC_Info detected")
        check(first.components.map(\.path) == ["Frameworks/Fat.framework", "Main Bundle", "PlugIns/Share.appex", "Frameworks/Foo.framework", "Frameworks/Legacy.dylib"],
              "main: components sorted by size")
        check(first.components.map(\.kind) == [.framework, .main, .appex, .framework, .framework], "main: component kinds")
        check(first.binaryCount == 0 && first.isScanning, "main: first report has not scanned binaries yet")

        check(last.binaryCount == 7, "main: binary count (\(last.binaryCount))")
        check(last.encryptedCount == 3, "main: encrypted count (\(last.encryptedCount))")
        check(last.architectures == ["arm64"], "main: architectures")
        check(last.linkedLibraries == ["/usr/lib/libSystem.B.dylib", "@rpath/Foo.framework/Foo", "/System/Library/Frameworks/WebKit.framework/WebKit"],
              "main: linked libraries")
        check(last.minimumOS == "16.0", "main: Info.plist minimum wins over the load command")
        check(!last.isScanning && last.scannedFiles == last.scanTotal && last.scanTotal == 15, "main: scan finished")
        check(last.totalSize == first.totalSize && last.fileCount == first.fileCount && last.iconPNG == first.iconPNG,
              "main: scanning keeps the first report intact")
        let flags = Dictionary(uniqueKeysWithValues: last.components.map { ($0.path, $0.isEncrypted) })
        check(flags == ["Main Bundle": true, "Frameworks/Foo.framework": false, "Frameworks/Fat.framework": true,
                        "Frameworks/Legacy.dylib": false, "PlugIns/Share.appex": true],
              "main: encrypted components (\(flags))")
        check(run.reports.count >= 2, "main: progress is reported")

        let again = await collect(url)
        timing("main.ipa again", again)
        check(again.error == nil && again.reports.count == 1 && again.reports.first?.binaryCount == 7,
              "main: a finished report is served from the cache in one go")
    }

    static func testCutShort(_ fixtures: URL) async {
        let url = fixtures.appendingPathComponent("main-cut.ipa")
        let cut = await collect(url, cancelAt: 1)
        check(cut.error is CancellationError, "cut: cancelling stops the scan (\(String(describing: cut.error)))")
        check(cut.reports.count == 1 && cut.reports.first?.binaryCount == 0, "cut: only the first report arrives")
    }

    static func testResumed(_ fixtures: URL) async {
        let resumed = await collect(fixtures.appendingPathComponent("main-cut.ipa"))
        timing("main-cut.ipa resumed", resumed)
        check(resumed.error == nil, "cut: resumes without error (\(String(describing: resumed.error)))")
        check(resumed.reports.first?.binaryCount == 0 && resumed.reports.last?.binaryCount == 7,
              "cut: resumes from the cached first report and finishes")
    }

    static func testNoMinimumOS(_ fixtures: URL, _ table: [String: [String: Any]]) async {
        let run = await collect(fixtures.appendingPathComponent("nomins.ipa"))
        timing("nomins.ipa", run)
        check(run.error == nil, "nomins: no error (\(String(describing: run.error)))")
        guard let first = run.reports.first, let last = run.reports.last else {
            check(false, "nomins: reports emitted")
            return
        }
        check(first.name == "Inner Name", "nomins: bundle name is used when there is no display name")
        check(last.minimumOS == "17.4.2", "nomins: minimum OS from LC_BUILD_VERSION (\(last.minimumOS))")
        check(first.iconPNG == iconBytes(table, "nomins.ipa", fixtures), "nomins: legacy icon key is found")
        check(first.fileCount == Int(number(table, "nomins.ipa", "fileCount")) && first.fileCount == 4, "nomins: directory entries are not files")
        check(first.totalSize == number(table, "nomins.ipa", "totalSize"), "nomins: unpacked size")
        check(last.binaryCount == 2 && last.encryptedCount == 0, "nomins: binaries (\(last.binaryCount)/\(last.encryptedCount))")
        check(last.architectures == ["arm64", "x86_64"], "nomins: fat main executable lists every slice")
        check(first.deviceFamilies == ["iPhone"], "nomins: device families")
        check(first.entitlements.isEmpty && first.teamIdentifier == nil && !first.hasSCInfo, "nomins: no profile and no license")
    }

    static func testPlain(_ fixtures: URL, _ table: [String: [String: Any]]) async {
        let run = await collect(fixtures.appendingPathComponent("bare.ipa"))
        timing("bare.ipa", run)
        check(run.error == nil, "bare: no error (\(String(describing: run.error)))")
        guard let last = run.reports.last else {
            check(false, "bare: reports emitted")
            return
        }
        check(last.name == "Bare", "bare: falls back to the .app directory name (\(last.name))")
        check(last.iconPNG == nil, "bare: no icon")
        check(last.minimumOS.isEmpty && last.version.isEmpty, "bare: missing values stay empty")
        check(last.fileCount == Int(number(table, "bare.ipa", "fileCount")) && last.binaryCount == 1, "bare: files and binaries")
    }

    static func testNoPayload(_ fixtures: URL) async {
        let run = await collect(fixtures.appendingPathComponent("nopayload.ipa"))
        check((run.error as? IPAInspector.InspectionError) == .noPayload, "nopayload: rejected (\(String(describing: run.error)))")
    }

    /// 只读摘要，用来看真实包的耗时和结果。
    static func summarize(_ url: URL) async {
        let run = await collect(url)
        guard let last = run.reports.last else {
            print("\(url.lastPathComponent): error \(String(describing: run.error))")
            return
        }
        timing(url.lastPathComponent, run)
        print("  \(last.name) \(last.version) (\(last.buildNumber)) min \(last.minimumOS) \(last.deviceFamilies.joined(separator: "/")) arch \(last.architectures.joined(separator: "/"))")
        print(String(format: "  files %d (%.1f MB unpacked, ipa %.1f MB) binaries %d encrypted %d components %d libraries %d icon %d bytes",
                     last.fileCount, Double(last.totalSize) / 1_048_576, Double(last.ipaSize) / 1_048_576,
                     last.binaryCount, last.encryptedCount, last.components.count, last.linkedLibraries.count, last.iconPNG?.count ?? 0))
        print("  team \(last.teamIdentifier ?? "-") profile \(last.profileName ?? "-") entitlements \(last.entitlements.count) scinfo \(last.hasSCInfo) scanning \(last.isScanning)")
        print("  components: \(last.components.map { "\($0.path.split(separator: "/").last ?? "")\($0.isEncrypted ? "🔒" : "")" }.joined(separator: ", "))")
    }
}
