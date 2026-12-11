import Foundation

enum TrustCacheVersion: UInt32, CaseIterable, Sendable {
    case v1 = 1
    case v2 = 2

    var title: String {
        switch self {
        case .v1: return "trust cache v1"
        case .v2: return "trust cache v2"
        }
    }
}

enum TrustCacheBuilder {
    static let cdhashLength = 20

    static func data(cdhashes: [Data], version: TrustCacheVersion = .v1) throws -> Data {
        let normalized = cdhashes.compactMap { $0.count >= cdhashLength ? $0.prefix(cdhashLength) : nil }
        guard !normalized.isEmpty else { throw MachOToolkitError.invalidArgument("empty cdhash list") }
        var flat: [UInt8] = []
        flat.reserveCapacity(normalized.count * cdhashLength)
        for item in normalized {
            flat.append(contentsOf: item)
        }
        var bytes: UnsafeMutablePointer<UInt8>?
        var size: UInt32 = 0
        let status = flat.withUnsafeBufferPointer { buffer in
            choma_trust_cache_build(buffer.baseAddress, UInt32(normalized.count), version.rawValue, &bytes, &size)
        }
        try MachOToolkit.check(status)
        guard let bytes else { throw MachOToolkitError.unknown("empty trust cache output") }
        defer { choma_free_bytes(bytes) }
        return Data(bytes: bytes, count: Int(size))
    }

    static func write(cdhashes: [Data], version: TrustCacheVersion = .v1, to url: URL) throws {
        let payload = try data(cdhashes: cdhashes, version: version)
        try payload.write(to: url, options: .atomic)
    }

    static func data(for binaries: [URL], version: TrustCacheVersion = .v1) throws -> Data {
        var hashes: [Data] = []
        for binary in binaries {
            hashes.append(contentsOf: try MachOToolkit.cdhashes(at: binary))
        }
        return try data(cdhashes: hashes, version: version)
    }

    static func cdhash(fromHex text: String) -> Data? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleaned.count == cdhashLength * 2 else { return nil }
        var result = Data(capacity: cdhashLength)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            result.append(byte)
            index = next
        }
        return result
    }
}
