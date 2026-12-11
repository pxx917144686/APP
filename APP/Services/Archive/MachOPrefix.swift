import Foundation

enum MachOPrefix {
    struct SliceEncryption: Equatable {
        let cpuType: UInt32
        let isEncrypted: Bool

        
        var isModern: Bool {
            cpuType == MachOPrefix.cpuTypeARM64 || cpuType == MachOPrefix.cpuTypeARM64_32
        }
    }

    struct Summary: Equatable {
        var architectures: [String] = []
        var libraries: [String] = []
        var minimumOS: String?
        var isEncrypted = false
        var hasUnreadSlices = false
        var slices: [SliceEncryption] = []

        
        
        
        
        var isEncryptedOnModernArchitectures: Bool {
            let modern = slices.filter(\.isModern)
            let relevant = modern.isEmpty ? slices : modern
            return relevant.contains { $0.isEncrypted }
        }
    }

    static let cpuTypeARM64: UInt32 = 0x0100_000C
    static let cpuTypeARM64_32: UInt32 = 0x0200_000C

    private static let magic64: UInt32 = 0xFEEDFACF
    private static let magic32: UInt32 = 0xFEEDFACE
    private static let fatMagic: UInt32 = 0xCAFEBABE
    private static let fatMagic64: UInt32 = 0xCAFEBABF
    private static let maxCommands: UInt32 = 4 << 20
    private static let fatTablePreview = 1 << 20

    static func looksLikeMachO(_ data: Data) -> Bool {
        guard data.count >= 4, let magic = u32(data, 0) else { return false }
        let magics: Set<UInt32> = [magic64, magic32, fatMagic, fatMagic64]
        return magics.contains(magic) || magics.contains(magic.byteSwapped)
    }

    static func headerLength(in data: Data) -> Int {
        guard let magic = u32(data, 0) else { return data.count }
        switch magic {
        case magic64, magic32:
            let commands = min(u32(data, 20) ?? 0, maxCommands)
            return (magic == magic64 ? 32 : 28) + Int(commands)
        case fatMagic, fatMagic64, fatMagic.byteSwapped, fatMagic64.byteSwapped:
            return fatTablePreview
        default:
            return data.count
        }
    }

    static func read(_ data: Data) -> Summary {
        guard let magic = u32(data, 0) else { return Summary() }
        switch magic {
        case magic64, magic32:
            return thin(data, at: 0)
        
        
        
        case fatMagic.byteSwapped, fatMagic64.byteSwapped:
            return fat(data, bigEndian: true)
        case fatMagic, fatMagic64:
            return fat(data, bigEndian: false)
        default:
            return Summary()
        }
    }

    private static func fat(_ data: Data, bigEndian: Bool) -> Summary {
        let magic = u32(data, 0) ?? 0
        let is64 = magic == fatMagic64 || magic == fatMagic64.byteSwapped
        guard let rawCount = u32(data, 4) else { return Summary() }
        let count = Int(bigEndian ? rawCount.byteSwapped : rawCount)
        guard count > 0, count <= 64 else { return Summary() }
        let entrySize = is64 ? 32 : 20

        var summary = Summary()
        for index in 0..<count {
            let entry = 8 + index * entrySize
            guard let rawType = u32(data, entry), let rawSubtype = u32(data, entry + 4) else {
                summary.hasUnreadSlices = true
                continue
            }
            let swapped = bigEndian
            let offset: UInt64
            if is64 {
                guard let raw = u64(data, entry + 8) else {
                    summary.hasUnreadSlices = true
                    continue
                }
                offset = swapped ? raw.byteSwapped : raw
            } else {
                guard let raw = u32(data, entry + 8) else {
                    summary.hasUnreadSlices = true
                    continue
                }
                offset = UInt64(swapped ? raw.byteSwapped : raw)
            }
            guard offset < UInt64(Int.max) else { continue }
            let start = Int(offset)
            guard start + 32 <= data.count else {
                summary.hasUnreadSlices = true
                continue
            }
            let type = swapped ? rawType.byteSwapped : rawType
            let subType = swapped ? rawSubtype.byteSwapped : rawSubtype
            let slice = thin(data, at: start, cpuType: type, cpuSubtype: subType)
            if slice.slices.isEmpty { summary.hasUnreadSlices = true }
            merge(&summary, slice)
        }
        return summary
    }

    private static func thin(_ data: Data, at start: Int, cpuType: UInt32? = nil, cpuSubtype: UInt32? = nil) -> Summary {
        var summary = Summary()
        guard let magic = u32(data, start), magic == magic64 || magic == magic32,
              let type = cpuType ?? u32(data, start + 4),
              let subType = cpuSubtype ?? u32(data, start + 8),
              let commandCount = u32(data, start + 16) else { return summary }
        if let name = architectureName(type, subType) {
            summary.architectures = [name]
        }

        var offset = start + (magic == magic64 ? 32 : 28)
        let end = min(data.count, offset + Int(min(u32(data, start + 20) ?? 0, maxCommands)))
        var remaining = Int(commandCount)
        while remaining > 0, offset + 8 <= end {
            guard let command = u32(data, offset), let size = u32(data, offset + 4), size >= 8,
                  offset + Int(size) <= end else { break }
            switch command {
            case 0x21, 0x2C:
                if let cryptSize = u32(data, offset + 12), let cryptid = u32(data, offset + 16) {
                    summary.isEncrypted = cryptid != 0 && cryptSize > 0
                }
            case 0x32:
                if summary.minimumOS == nil {
                    summary.minimumOS = u32(data, offset + 12).map(versionText)
                }
            case 0x24, 0x25:
                if summary.minimumOS == nil {
                    summary.minimumOS = u32(data, offset + 8).map(versionText)
                }
            case 0xC, 0x80000018, 0x8000001F:
                if let nameOffset = u32(data, offset + 8) {
                    let nameStart = offset + Int(nameOffset)
                    if nameStart < offset + Int(size), let name = cString(data, nameStart, offset + Int(size)) {
                        summary.libraries.append(name)
                    }
                }
            default:
                break
            }
            offset += Int(size)
            remaining -= 1
        }
        summary.slices = [SliceEncryption(cpuType: type, isEncrypted: summary.isEncrypted)]
        return summary
    }

    private static func merge(_ summary: inout Summary, _ slice: Summary) {
        for architecture in slice.architectures where !summary.architectures.contains(architecture) {
            summary.architectures.append(architecture)
        }
        if summary.minimumOS == nil {
            summary.minimumOS = slice.minimumOS
        }
        if summary.libraries.isEmpty {
            summary.libraries = slice.libraries
        }
        if slice.isEncrypted {
            summary.isEncrypted = true
        }
        for info in slice.slices where !summary.slices.contains(where: { $0.cpuType == info.cpuType }) {
            summary.slices.append(info)
        }
    }

    private static func architectureName(_ type: UInt32, _ subType: UInt32) -> String? {
        switch type {
        case 0x0100000C:
            switch subType & 0x00FF_FFFF {
            case 2: return "arm64e"
            case 12: return "arm64e.x1"
            default: return "arm64"
            }
        case 12: return "armv7"
        case 0x01000007: return "x86_64"
        case 0x0200000C: return "arm64_32"
        default: return nil
        }
    }

    private static func cString(_ data: Data, _ start: Int, _ end: Int) -> String? {
        var stop = start
        while stop < end, data[data.startIndex + stop] != 0 {
            stop += 1
        }
        guard stop > start else { return nil }
        return String(data: data[(data.startIndex + start)..<(data.startIndex + stop)], encoding: .utf8)
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }

    private static func u64(_ data: Data, _ offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= data.count else { return nil }
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) }
    }

    private static func versionText(_ version: UInt32) -> String {
        let major = version >> 16
        let minor = (version >> 8) & 0xFF
        let patch = version & 0xFF
        if patch != 0 { return "\(major).\(minor).\(patch)" }
        if minor != 0 { return "\(major).\(minor)" }
        return "\(major)"
    }
}
