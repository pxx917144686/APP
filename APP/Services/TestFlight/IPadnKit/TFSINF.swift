import Foundation

@_silgen_name("tf_add_sinf")
private func tf_add_sinf_c(_ ipa: UnsafePointer<CChar>?,
                           _ entry: UnsafePointer<CChar>?,
                           _ data: UnsafePointer<UInt8>?,
                           _ size: UInt32) -> Int32

@_silgen_name("tf_zip_open_read")
private func tf_zip_open_read_c(_ path: UnsafePointer<CChar>?) -> OpaquePointer?

@_silgen_name("tf_zip_close_read")
private func tf_zip_close_read_c(_ handle: OpaquePointer?)

@_silgen_name("tf_zip_count")
private func tf_zip_count_c(_ handle: OpaquePointer?) -> Int32

@_silgen_name("tf_zip_name")
private func tf_zip_name_c(_ handle: OpaquePointer?, _ index: UInt32) -> UnsafePointer<CChar>?

@_silgen_name("tf_zip_read")
private func tf_zip_read_c(_ handle: OpaquePointer?,
                           _ entry: UnsafePointer<CChar>?,
                           _ data: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                           _ size: UnsafeMutablePointer<UInt32>?) -> Int32

@_silgen_name("tf_free")
private func tf_free_c(_ pointer: UnsafeMutableRawPointer?)

@_silgen_name("tf_last_error")
private func tf_last_error_c() -> UnsafePointer<CChar>?

public enum TFSINF {

    public struct Report: Sendable {
        public var paths: [String] = []
        public var sizes: [Int] = []
        public var members: Int = 0
        public var addedCount: Int = 0
    }

    public static func install(metadata: Data, ipa: URL) throws -> Report {
        guard let records = try records(fromMetadata: metadata), !records.isEmpty else {
            return Report()
        }
        var report = Report()
        guard let handle = ipa.path.withCString({ tf_zip_open_read_c($0) }) else {
            throw TFError.malformed("SINF: cannot open \(ipa.lastPathComponent): \(lastError())")
        }
        let names = names(of: handle)
        let existingNames = Set(names)
        tf_zip_close_read_c(handle)
        guard let root = appRoot(in: names) else {
            throw TFError.malformed("SINF: no Payload/<App>.app/Info.plist in IPA")
        }
        let paths = try sinfPaths(root: root, names: names, ipa: ipa)
        guard paths.count == records.count else {
            throw TFError.malformed("SINF: \(records.count) records but \(paths.count) manifest paths")
        }
        var seenAdded = Set<String>()
        for (index, record) in records.enumerated() {
            let entry = root + paths[index]
            try validate(entry: entry)
            let size = UInt32(record.count)
            let ok = ipa.path.withCString { ipaPointer in
                entry.withCString { entryPointer in
                    record.withUnsafeBytes { raw in
                        tf_add_sinf_c(ipaPointer, entryPointer,
                                      raw.bindMemory(to: UInt8.self).baseAddress, size)
                    }
                }
            }
            guard ok == 1 else {
                throw TFError.malformed("SINF: add \(entry) failed: \(lastError())")
            }
            if !existingNames.contains(entry) && seenAdded.insert(entry).inserted {
                report.addedCount += 1
            }
            report.paths.append(entry)
            report.sizes.append(record.count)
        }
        guard let after = ipa.path.withCString({ tf_zip_open_read_c($0) }) else {
            throw TFError.malformed("SINF: cannot reopen \(ipa.lastPathComponent): \(lastError())")
        }
        report.members = Int(tf_zip_count_c(after))
        tf_zip_close_read_c(after)
        for (index, entry) in report.paths.enumerated() {
            try verify(ipa: ipa, entry: entry, expected: records[index])
        }
        return report
    }

    public static func verifyArchive(ipa: URL) throws -> Int {
        guard let handle = ipa.path.withCString({ tf_zip_open_read_c($0) }) else {
            throw TFError.malformed("testzip: cannot open \(ipa.lastPathComponent): \(lastError())")
        }
        defer { tf_zip_close_read_c(handle) }
        let count = Int(tf_zip_count_c(handle))
        for name in names(of: handle) {
            var pointer: UnsafeMutablePointer<UInt8>?
            var size: UInt32 = 0
            let ok = name.withCString { tf_zip_read_c(handle, $0, &pointer, &size) }
            if let pointer { tf_free_c(pointer) }
            guard ok == 1 else {
                throw TFError.malformed("testzip: \(name) failed CRC: \(lastError())")
            }
        }
        return count
    }

    public static func memberCount(ipa: URL) -> Int {
        guard let handle = ipa.path.withCString({ tf_zip_open_read_c($0) }) else { return -1 }
        defer { tf_zip_close_read_c(handle) }
        return Int(tf_zip_count_c(handle))
    }

    public static func members(ipa: URL) -> [String] {
        guard let handle = ipa.path.withCString({ tf_zip_open_read_c($0) }) else { return [] }
        defer { tf_zip_close_read_c(handle) }
        return names(of: handle)
    }

    public static func bundleID(ipa: URL) -> String? {
        guard let root = appRoot(in: members(ipa: ipa)),
              let data = read(ipa: ipa, entry: root + "Info.plist"),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let value = plist["CFBundleIdentifier"] as? String else {
            return nil
        }
        return value
    }

    private static func mainExecutablePath(in names: [String], ipa: URL) -> String? {
        guard let root = appRoot(in: names),
              let data = read(ipa: ipa, entry: root + "Info.plist"),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let exe = plist["CFBundleExecutable"] as? String, !exe.isEmpty else {
            return nil
        }
        return root + exe
    }

    public static func encryptedMachOCount(ipa: URL, limit: Int = 96 << 20,
                                          skipped: inout [String]) -> Int {
        var count = 0
        let allNames = members(ipa: ipa)
        let mainExe = mainExecutablePath(in: allNames, ipa: ipa)
        let directory = ZipReader(url: ipa)
        let headerBytes = 256 << 10
        for name in allNames where isExecutableCandidate(name, mainExecutable: mainExe) {
            if let prefix = directory?.prefix(named: name, maxBytes: headerBytes) {
                switch MachOBinary.inspectCryptid(in: prefix) {
                case .found(let cid):
                    if cid != 0 {
                        count += 1
                        skipped.append("enc:" + name)
                    }
                    continue
                case .notMachO:
                    continue
                case .needsFullSlice:
                    break
                }
            }
            if let declared = directory?.uncompressedSize(named: name), declared > limit {
                skipped.append(name)
                continue
            }
            guard let data = read(ipa: ipa, entry: name) else { continue }
            guard data.count <= limit else { skipped.append(name); continue }
            guard let cid = cryptid(of: data) else { continue }
            if cid != 0 {
                count += 1
                skipped.append("enc:" + name)
            }
        }
        return count
    }

    private static let nonExecutableExtensions: Set<String> = [
        "plist", "nib", "car", "png", "jpg", "jpeg", "gif", "webp", "svg", "pdf",
        "json", "strings", "stringsdict", "xcstrings", "xml", "html", "css", "js",
        "txt", "md", "rtf", "csv", "yaml", "yml", "toml", "ini", "cfg", "conf",
        "ttf", "otf", "ttc", "woff", "woff2", "wav", "mp3", "m4a", "aac", "ogg",
        "mp4", "mov", "m4v", "webm", "avi", "metallib", "momd", "mom", "omo",
        "storyboardc", "bundle", "lproj", "scn", "usdz", "dae", "obj", "mtl",
        "assets", "asset", "ress", "resource", "unity3d", "pak", "bin", "dat",
        "db", "sqlite", "sqlite3", "realm", "sinf", "supf", "supp", "supx",
        "mobileprovision", "cer", "crt", "der", "pem", "p12", "xcent", "entitlements",
        "zip", "gz", "bz2", "xz", "lz4", "zst", "tar", "7z", "rar",
        "h", "m", "mm", "c", "cc", "cpp", "swift", "modulemap", "swiftmodule", "swiftdoc",
    ]

    static func isExecutableCandidate(_ name: String, mainExecutable: String? = nil) -> Bool {
        if let mainExecutable, name == mainExecutable { return true }
        guard name.hasPrefix("Payload/"), !name.hasSuffix("/") else { return false }
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        guard let lastSub = parts.last, !lastSub.isEmpty else { return false }
        let last = String(lastSub)
        if last.hasPrefix(".") { return false }
        if parts.count == 4, parts[2] == "Frameworks", last.lowercased().hasSuffix(".dylib") {
            return true
        }
        guard parts.count == 3 || parts.count == 5 else { return false }
        if parts.count == 5 {
            let parent = parts[2]
            guard parent == "Frameworks" || parent == "PlugIns" else { return false }
        }
        if let dot = last.lastIndex(of: ".") {
            let ext = last[last.index(after: dot)...].lowercased()
            if nonExecutableExtensions.contains(ext) { return false }
        }
        return true
    }

    static func cryptid(of data: Data) -> Int32? {
        MachOBinary.cryptid(in: data)
    }

    private static func records(fromMetadata metadata: Data) throws -> [Data]? {
        guard let root = try? JSONSerialization.jsonObject(with: metadata) else { return nil }
        var candidates: [String] = []
        func walk(_ node: Any) {
            if let dictionary = node as? [String: Any] {
                for (key, value) in dictionary {
                    if key == "sinf", let text = value as? String, !text.isEmpty {
                        candidates.append(text)
                    }
                    walk(value)
                }
            } else if let array = node as? [Any] {
                for value in array { walk(value) }
            }
        }
        walk(root)
        guard !candidates.isEmpty else { return nil }

        var lastError: Error?
        for text in candidates {
            do {
                let parsed = try parse(text)
                if !parsed.isEmpty { return parsed }
            } catch {
                lastError = error
            }
        }
        if let lastError { throw lastError }
        return nil
    }

    private static func parse(_ text: String) throws -> [Data] {
        let trimmed = text.drop { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" }
        var plistBytes: Data
        if trimmed.hasPrefix("<") {
            plistBytes = Data(trimmed.utf8)
        } else {
            guard let decoded = Data(base64Encoded: text) else { return [] }
            plistBytes = decoded
        }
        let parsed = try PropertyListSerialization.propertyList(from: plistBytes, options: [], format: nil)
        var array: [Any]?
        if let dictionary = parsed as? [String: Any] {
            array = dictionary["sinfs"] as? [Any]
        } else {
            array = parsed as? [Any]
        }
        guard let array, !array.isEmpty else { return [] }
        var records: [Data] = []
        for element in array {
            guard let dictionary = element as? [String: Any],
                  let blob = dictionary["sinf"] as? Data, !blob.isEmpty else {
                throw TFError.malformed("SINF: invalid record in metadata sinf plist")
            }
            records.append(blob)
        }
        return records
    }

    private static func names(of handle: OpaquePointer) -> [String] {
        let count = Int(tf_zip_count_c(handle))
        guard count > 0 else { return [] }
        var result: [String] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            if let pointer = tf_zip_name_c(handle, UInt32(index)) {
                result.append(String(cString: pointer))
            }
        }
        return result
    }

    private static func appRoot(in names: [String]) -> String? {
        let candidates = names.filter {
            $0.hasPrefix("Payload/") && $0.hasSuffix(".app/Info.plist") &&
                $0.split(separator: "/").count == 3
        }
        guard candidates.count == 1, let name = candidates.first else { return nil }
        return String(name.dropLast("Info.plist".count))
    }

    private static func sinfPaths(root: String, names: [String], ipa: URL) throws -> [String] {
        let manifest = root + "SC_Info/Manifest.plist"
        if names.contains(manifest) {
            guard let data = read(ipa: ipa, entry: manifest) else {
                throw TFError.malformed("SINF: cannot read \(manifest)")
            }
            let parsed = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            guard let dictionary = parsed as? [String: Any],
                  let paths = dictionary["SinfPaths"] as? [String], !paths.isEmpty else {
                throw TFError.malformed("SINF: \(manifest) has no SinfPaths")
            }
            return paths
        }
        let infoPath = root + "Info.plist"
        guard let data = read(ipa: ipa, entry: infoPath),
              let parsed = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let executable = parsed["CFBundleExecutable"] as? String, !executable.isEmpty else {
            throw TFError.malformed("SINF: cannot derive the executable name")
        }
        return ["SC_Info/\(executable).sinf"]
    }

    private static func read(ipa: URL, entry: String) -> Data? {
        guard let handle = ipa.path.withCString({ tf_zip_open_read_c($0) }) else { return nil }
        defer { tf_zip_close_read_c(handle) }
        var pointer: UnsafeMutablePointer<UInt8>?
        var size: UInt32 = 0
        let ok = entry.withCString { tf_zip_read_c(handle, $0, &pointer, &size) }
        guard ok == 1, let pointer else { return nil }
        defer { tf_free_c(pointer) }
        return Data(bytes: pointer, count: Int(size))
    }

    private static func validate(entry: String) throws {
        guard !entry.hasPrefix("/"), entry.hasSuffix(".sinf"),
              !entry.contains(".."), !entry.contains("\0"), !entry.contains("//"),
              entry.contains("/SC_Info/") else {
            throw TFError.malformed("SINF: unsafe member path \(entry)")
        }
    }

    private static func verify(ipa: URL, entry: String, expected: Data) throws {
        guard let data = read(ipa: ipa, entry: entry), data == expected else {
            throw TFError.malformed("SINF: verification of \(entry) failed")
        }
    }

    private static func lastError() -> String {
        guard let pointer = tf_last_error_c() else { return "unknown error" }
        return String(cString: pointer)
    }
}
