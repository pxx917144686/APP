import Foundation
import MachOKit

enum MachOBinary {
    private static let minimumHeaderBytes: UInt64 = 32

    static func slices(url: URL) -> [MachOFile] {
        guard let size = fileSize(of: url), size >= minimumHeaderBytes else { return [] }
        guard let file = try? loadFromFile(url: url) else { return [] }
        switch file {
        case .machO(let machO):
            return loadCommandsFit(machO, in: size) ? [machO] : []
        case .fat(let fat):
            return fat.arches.compactMap { arch in
                guard arch.offset <= size, size - arch.offset >= minimumHeaderBytes else { return nil }
                guard let machO = try? MachOFile(url: url, headerStartOffset: Int(arch.offset)) else { return nil }
                return loadCommandsFit(machO, in: size) ? machO : nil
            }
        }
    }

    static func looksLikeMachO(_ header: Data) -> Bool {
        guard header.count >= 4 else { return false }
        let raw = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        return Magic(rawValue: raw) != nil || Magic(rawValue: raw.byteSwapped) != nil
    }

    static func architectureName(_ machO: MachOFile) -> String? {
        architectureName(machO.header.cpuType, machO.header.cpuSubType)
    }

    static func architectureName(_ type: CPUType?, _ subType: CPUSubType?) -> String? {
        switch type {
        case .arm64:
            if case .arm64(let sub) = subType {
                if sub == .arm64e_x1 { return "arm64e.x1" }
                if sub == .arm64e { return "arm64e" }
            }
            return "arm64"
        case .arm:
            return "armv7"
        case .x86_64:
            return "x86_64"
        case .arm64_32:
            return "arm64_32"
        default:
            return nil
        }
    }

    static func encryptionInfo(_ machO: MachOFile) -> MachOEncryptionInfo {
        let cpuType = UInt32(bitPattern: machO.header.cpu.typeRawValue)
        for command in machO.loadCommands {
            switch command {
            case .encryptionInfo(let info):
                return MachOEncryptionInfo(cpuType: cpuType,
                                           cryptid: UInt32(truncatingIfNeeded: info.cryptId),
                                           cryptSize: info.layout.cryptsize)
            case .encryptionInfo64(let info):
                return MachOEncryptionInfo(cpuType: cpuType,
                                           cryptid: UInt32(truncatingIfNeeded: info.cryptId),
                                           cryptSize: info.layout.cryptsize)
            default:
                continue
            }
        }
        return MachOEncryptionInfo(cpuType: cpuType, cryptid: 0, cryptSize: 0)
    }

    static func minimumOS(_ machO: MachOFile) -> String? {
        for command in machO.loadCommands {
            switch command {
            case .buildVersion(let info):
                return versionText(info.minos)
            case .versionMinIphoneos(let info):
                return versionText(info.version)
            case .versionMinMacosx(let info):
                return versionText(info.version)
            default:
                continue
            }
        }
        return nil
    }

    static func linkedLibraries(_ machO: MachOFile) -> [String] {
        machO.dependencies.compactMap { dependency in
            switch dependency.type {
            case .load, .weakLoad, .reexport:
                return dependency.dylib.name
            default:
                return nil
            }
        }
    }

    enum CryptidInspection {
        case found(Int32)
        case notMachO
        case needsFullSlice
    }

    static func cryptid(in data: Data) -> Int32? {
        switch inspectCryptid(in: data) {
        case .found(let cryptid): return cryptid
        case .notMachO, .needsFullSlice: return nil
        }
    }

    static func inspectCryptid(in data: Data) -> CryptidInspection {
        guard data.count >= 32 else { return .notMachO }
        let magic = data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        switch magic {
        case 0xFEEDFACF, 0xFEEDFACE:
            if let cryptid = thinCryptid(in: data, at: 0) { return .found(cryptid) }
            return .notMachO
        case 0xBEBAFECA, 0xCAFEBABE, 0xBFBAFECA, 0xCAFEBABF:
            let isBigEndian = (magic == 0xBEBAFECA || magic == 0xBFBAFECA)
            let isFat64 = (magic == 0xBFBAFECA || magic == 0xCAFEBABF)
            let rawCount = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }
            let count = Int(isBigEndian ? UInt32(bigEndian: rawCount) : rawCount)
            guard count > 0, count <= 16 else { return .notMachO }
            let entrySize = isFat64 ? 32 : 20
            guard 8 + count * entrySize <= data.count else { return .needsFullSlice }
            var sawZero = false
            var needsFullSlice = false
            for index in 0..<count {
                let entryOffset = 8 + index * entrySize
                let sliceOffset: Int
                if isFat64 {
                    let rawOffset = data.withUnsafeBytes {
                        $0.loadUnaligned(fromByteOffset: entryOffset + 8, as: UInt64.self)
                    }
                    let value = isBigEndian ? UInt64(bigEndian: rawOffset) : rawOffset
                    guard value <= UInt64(Int.max) else { continue }
                    sliceOffset = Int(value)
                } else {
                    let rawOffset = data.withUnsafeBytes {
                        $0.loadUnaligned(fromByteOffset: entryOffset + 8, as: UInt32.self)
                    }
                    sliceOffset = Int(isBigEndian ? UInt32(bigEndian: rawOffset) : rawOffset)
                }
                guard sliceOffset >= 0, sliceOffset + 32 <= data.count else {
                    needsFullSlice = true
                    continue
                }
                guard let cryptid = thinCryptid(in: data, at: sliceOffset) else { continue }
                if cryptid != 0 { return .found(cryptid) }
                sawZero = true
            }
            if needsFullSlice { return .needsFullSlice }
            return sawZero ? .found(0) : .notMachO
        default:
            return .notMachO
        }
    }

    private static func thinCryptid(in data: Data, at sliceOffset: Int) -> Int32? {
        guard sliceOffset >= 0, sliceOffset + 32 <= data.count else { return nil }
        let magic = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: sliceOffset, as: UInt32.self) }
        let is64: Bool
        switch magic {
        case 0xFEEDFACF: is64 = true
        case 0xFEEDFACE: is64 = false
        default: return nil
        }
        let headerSize = is64 ? 32 : 28
        let count: UInt32 = data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: sliceOffset + 16, as: UInt32.self)
        }
        var offset = sliceOffset + headerSize
        for _ in 0..<count {
            guard offset + 8 <= data.count else { return nil }
            let command: UInt32 = data.withUnsafeBytes {
                $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            }
            let size: UInt32 = data.withUnsafeBytes {
                $0.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)
            }
            let commandSize = Int(size)
            guard commandSize >= 8 else { return nil }
            if command == 0x21 || command == 0x2C {
                guard offset + 20 <= data.count else { return nil }
                return data.withUnsafeBytes {
                    $0.loadUnaligned(fromByteOffset: offset + 16, as: Int32.self)
                }
            }
            offset += commandSize
        }
        return nil
    }

    private static func fileSize(of url: URL) -> UInt64? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else { return nil }
        return UInt64(size)
    }

    private static func loadCommandsFit(_ machO: MachOFile, in size: UInt64) -> Bool {
        guard machO.header.magic?.isFat == false else { return false }
        let count = UInt64(machO.header.layout.ncmds)
        let length = UInt64(machO.header.layout.sizeofcmds)
        guard count > 0 else { return false }
        let start = UInt64(machO.cmdsStartOffset)
        guard start <= size, size - start >= length else { return false }
        return length >= count * 8
    }

    private static func versionText(_ version: Version) -> String {
        if version.patch != 0 { return "\(version.major).\(version.minor).\(version.patch)" }
        if version.minor != 0 { return "\(version.major).\(version.minor)" }
        return "\(version.major)"
    }
}

struct MachOEncryptionInfo {
    let cpuType: UInt32
    let cryptid: UInt32
    let cryptSize: UInt32

    var isEncrypted: Bool { cryptid != 0 && cryptSize > 0 }

    
    var isModern: Bool { cpuType == 0x0100_000C || cpuType == 0x0200_000C }
}

extension Array where Element == MachOEncryptionInfo {
    
    
    
    var isEncryptedOnModernArchitectures: Bool {
        let modern = filter(\.isModern)
        return (modern.isEmpty ? self : modern).contains(where: \.isEncrypted)
    }
}

enum MachOScanner {
    static func looksLikeMachO(_ header: Data) -> Bool {
        MachOBinary.looksLikeMachO(header)
    }

    static func scan(fileURL: URL) -> [MachOEncryptionInfo] {
        MachOBinary.slices(url: fileURL).map(MachOBinary.encryptionInfo)
    }
}
