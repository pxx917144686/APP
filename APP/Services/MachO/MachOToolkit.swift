import Foundation

enum MachOToolkitError: LocalizedError, Equatable {
    case open(String)
    case format(String)
    case noSignature
    case write(String)
    case noSpace(String)
    case notFound(String)
    case invalidArgument(String)
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .open(let detail): return "mach-o open failed: \(detail)"
        case .format(let detail): return "mach-o format error: \(detail)"
        case .noSignature: return "mach-o has no code signature"
        case .write(let detail): return "mach-o write failed: \(detail)"
        case .noSpace(let detail): return "mach-o header has no room: \(detail)"
        case .notFound(let detail): return "mach-o entry not found: \(detail)"
        case .invalidArgument(let detail): return "mach-o invalid argument: \(detail)"
        case .unknown(let detail): return "mach-o error: \(detail)"
        }
    }
}

struct MachOSliceInfo: Sendable, Identifiable {
    let index: Int
    let cpuType: UInt32
    let cpuSubType: UInt32
    let fileType: UInt32
    let commandCount: UInt32
    let platform: UInt32
    let minimumOS: UInt32
    let sdk: UInt32
    let signatureOffset: UInt32
    let signatureSize: UInt32
    let isEncrypted: Bool
    let isSigned: Bool
    let hasBuildVersion: Bool

    var id: Int { index }

    var architecture: String {
        switch cpuType {
        case 0x0100_000C:
            switch cpuSubType & 0xFF {
            case 2: return "arm64e"
            case 12: return "arm64e.x1"
            default: return "arm64"
            }
        case 0x0100_0007: return "x86_64"
        case 12:
            return cpuSubType == 11 ? "armv7s" : "armv7"
        case 0x0200_000C: return "arm64_32"
        default: return String(format: "cpu%u.%u", cpuType, cpuSubType)
        }
    }

    var minimumOSText: String { MachOToolkit.versionText(minimumOS) }
    var sdkText: String { MachOToolkit.versionText(sdk) }
}

struct MachOSignature: Sendable {
    let cdhash: String
    let cdhashData: Data
    let hashType: UInt8
    let flags: UInt32
    let identifier: String
    let teamID: String
    let hasCMS: Bool
    let hasEntitlements: Bool
    let hasDEREntitlements: Bool

    var isAdHoc: Bool { !hasCMS }
}

enum MachOToolkit {
    static let platformIOS: UInt32 = 2

    static func slices(at url: URL) throws -> [MachOSliceInfo] {
        var buffer = [choma_slice_info](repeating: choma_slice_info(), count: 8)
        var count: UInt32 = 0
        let status = url.path.withCString { path in
            buffer.withUnsafeMutableBufferPointer { pointer in
                choma_inspect(path, pointer.baseAddress, UInt32(pointer.count), &count)
            }
        }
        try check(status)
        return (0..<Int(min(count, UInt32(buffer.count)))).map { index in
            let raw = buffer[index]
            return MachOSliceInfo(
                index: index,
                cpuType: raw.cpuType,
                cpuSubType: raw.cpuSubType,
                fileType: raw.fileType,
                commandCount: raw.commandCount,
                platform: raw.platform,
                minimumOS: raw.minOS,
                sdk: raw.sdk,
                signatureOffset: raw.signatureOffset,
                signatureSize: raw.signatureSize,
                isEncrypted: raw.encrypted,
                isSigned: raw.signedBinary,
                hasBuildVersion: raw.buildVersion
            )
        }
    }

    static func signature(at url: URL, slice: Int = -1) throws -> MachOSignature {
        var info = choma_signature_info()
        let status = url.path.withCString { path in
            choma_signature(path, Int32(slice), &info)
        }
        try check(status)
        let data = withUnsafeBytes(of: info.cdhash) { Data($0) }
        return MachOSignature(
            cdhash: data.map { String(format: "%02x", $0) }.joined(),
            cdhashData: data,
            hashType: info.hashType,
            flags: info.flags,
            identifier: cString(of: &info.identifier),
            teamID: cString(of: &info.teamID),
            hasCMS: info.hasCMS,
            hasEntitlements: info.hasEntitlements,
            hasDEREntitlements: info.hasDEREntitlements
        )
    }

    @discardableResult
    static func stripSignature(at url: URL, slice: Int = -1) throws -> Bool {
        var changed = false
        let status = url.path.withCString { path in
            choma_strip_signature(path, Int32(slice), &changed)
        }
        try check(status)
        return changed
    }

    @discardableResult
    static func stripAllSignatures(at url: URL) throws -> Int {
        let count = try slices(at: url).count
        var stripped = 0
        for index in 0..<count {
            var changed = false
            let status = url.path.withCString { path in
                choma_strip_signature(path, Int32(index), &changed)
            }
            if status == statusCode(choma_error_no_signature) {
                continue
            }
            try check(status)
            if changed { stripped += 1 }
        }
        return stripped
    }

    @discardableResult
    static func inject(dylib path: String, into url: URL, weak: Bool = true, slice: Int = -1) throws -> Bool {
        var changed = false
        let status = url.path.withCString { filePath in
            path.withCString { libraryPath in
                choma_inject_dylib(filePath, Int32(slice), libraryPath, weak, &changed)
            }
        }
        try check(status)
        return changed
    }

    @discardableResult
    static func remove(dylib path: String, from url: URL, slice: Int = -1) throws -> Bool {
        var changed = false
        let status = url.path.withCString { filePath in
            path.withCString { libraryPath in
                choma_remove_dylib(filePath, Int32(slice), libraryPath, &changed)
            }
        }
        try check(status)
        return changed
    }

    static func setPlatform(_ platform: UInt32, minimumOS: String?, sdk: String?, at url: URL, slice: Int = -1) throws {
        let status = url.path.withCString { path in
            withOptionalCString(minimumOS) { minPointer in
                withOptionalCString(sdk) { sdkPointer in
                    choma_set_platform(path, Int32(slice), platform, minPointer, sdkPointer)
                }
            }
        }
        try check(status)
    }

    static func linkedLibraries(at url: URL) throws -> [String] {
        var raw: UnsafeMutablePointer<CChar>?
        let status = url.path.withCString { path in
            choma_dylib_list(path, &raw)
        }
        try check(status)
        defer { choma_free_bytes(raw) }
        guard let raw else { return [] }
        return String(cString: raw)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
    }

    static func cdhashes(at url: URL) throws -> [Data] {
        let all = try slices(at: url)
        var result: [Data] = []
        for slice in all {
            guard let signature = try? signature(at: url, slice: slice.index) else { continue }
            result.append(signature.cdhashData)
        }
        return result
    }

    static func versionText(_ value: UInt32) -> String {
        let major = value >> 16
        let minor = (value >> 8) & 0xFF
        let patch = value & 0xFF
        if patch != 0 { return "\(major).\(minor).\(patch)" }
        return "\(major).\(minor)"
    }

    static func check(_ status: Int32) throws {
        guard status != statusCode(choma_ok) else { return }
        let message = String(cString: choma_last_error())
        switch status {
        case statusCode(choma_error_open): throw MachOToolkitError.open(message)
        case statusCode(choma_error_format): throw MachOToolkitError.format(message)
        case statusCode(choma_error_no_signature): throw MachOToolkitError.noSignature
        case statusCode(choma_error_write): throw MachOToolkitError.write(message)
        case statusCode(choma_error_no_space): throw MachOToolkitError.noSpace(message)
        case statusCode(choma_error_not_found): throw MachOToolkitError.notFound(message)
        case statusCode(choma_error_argument): throw MachOToolkitError.invalidArgument(message)
        default: throw MachOToolkitError.unknown(message)
        }
    }

    static func statusCode(_ value: choma_status) -> Int32 {
        Int32(bitPattern: value.rawValue)
    }

    private static func cString<T>(of tuple: inout T) -> String {
        withUnsafePointer(to: &tuple) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) {
                String(cString: $0)
            }
        }
    }

    private static func withOptionalCString<Result>(_ value: String?, _ body: (UnsafePointer<CChar>?) -> Result) -> Result {
        guard let value else { return body(nil) }
        return value.withCString { body($0) }
    }
}
