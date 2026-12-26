import Foundation

struct MachOAuditSlice {
    var arch: String
    var bits: Int
    var littleEndian: Bool
    var cputype: UInt32
    var cpusubtype: UInt32
    var fileType: UInt32
    var flags: UInt32
    var ncmds: UInt32
    var segments: [MachOSegmentInfo]
    var dylibs: [String]
    var rpaths: [String]
    var uuid: String?
    var platform: String?
    var minOS: String?
    var sdk: String?
    var sourceVersion: String?
    var encryption: AuditEncryptionInfo
    var codeSignatureRef: MachODataRef?
    var symtabRef: MachOSymtabRef?
    var importedSymbols: [String]
    var symbolCount: Int
    var codeDirectory: MachOCodeDirectory?
    var entitlementsXML: String?
    var derEntitlementsSize: Int
    var cmsPresent: Bool
}

struct MachOSegmentInfo: Codable, Sendable {
    var name: String
    var vmaddr: UInt64
    var vmsize: UInt64
    var fileoff: UInt64
    var filesize: UInt64
    var initProt: UInt32
    var maxProt: UInt32
    var sections: [String]
}

struct AuditEncryptionInfo: Codable, Sendable {
    var present: Bool
    var cryptID: UInt32
    var cryptOffset: UInt64
    var cryptSize: UInt64
}

struct MachODataRef: Codable, Sendable {
    var offset: Int
    var size: Int
}

struct MachOSymtabRef: Codable, Sendable {
    var symoff: Int
    var nsyms: Int
    var stroff: Int
    var strsize: Int
}

struct MachOCodeDirectory: Codable, Sendable {
    var version: UInt32
    var flags: UInt32
    var identifier: String
    var teamID: String
    var hashType: UInt8
    var platform: UInt8
    var pageSize: Int
    var nCodeSlots: UInt32
    var execSegFlags: UInt64
}

struct MachOBinaryAudit {
    var type: String
    var archs: [String]
    var slices: [MachOAuditSlice]
}

struct MachOByteReader {
    let bytes: [UInt8]
    var pos: Int
    var littleEndian: Bool

    init(bytes: [UInt8], pos: Int = 0, littleEndian: Bool) {
        self.bytes = bytes
        self.pos = pos
        self.littleEndian = littleEndian
    }

    mutating func u8() -> UInt8 {
        let v = pos < bytes.count ? bytes[pos] : 0
        pos += 1
        return v
    }

    mutating func u16() -> UInt16 {
        let a = UInt16(pos < bytes.count ? bytes[pos] : 0)
        let b = UInt16(pos + 1 < bytes.count ? bytes[pos + 1] : 0)
        pos += 2
        return littleEndian ? a | (b << 8) : (a << 8) | b
    }

    mutating func u32() -> UInt32 {
        let a = u16()
        let b = u16()
        return littleEndian ? UInt32(a) | (UInt32(b) << 16) : (UInt32(a) << 16) | UInt32(b)
    }

    mutating func u64() -> UInt64 {
        let a = u32()
        let b = u32()
        return littleEndian ? UInt64(a) | (UInt64(b) << 32) : (UInt64(a) << 32) | UInt64(b)
    }

    mutating func u16be() -> UInt16 {
        let saved = littleEndian
        littleEndian = false
        let v = u16()
        littleEndian = saved
        return v
    }

    mutating func u32be() -> UInt32 {
        let saved = littleEndian
        littleEndian = false
        let v = u32()
        littleEndian = saved
        return v
    }

    mutating func u64be() -> UInt64 {
        let saved = littleEndian
        littleEndian = false
        let v = u64()
        littleEndian = saved
        return v
    }

    mutating func fixedString(_ length: Int) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(length)
        for i in 0..<length {
            let b = pos + i < bytes.count ? bytes[pos + i] : 0
            if b == 0 { break }
            out.append(b)
        }
        pos += length
        return String(decoding: out, as: UTF8.self)
    }

    mutating func nullTerminated(limit: Int) -> String {
        var out: [UInt8] = []
        let end = min(bytes.count, pos + limit)
        while pos < end {
            let b = bytes[pos]
            pos += 1
            if b == 0 { break }
            out.append(b)
        }
        return String(decoding: out, as: UTF8.self)
    }

    mutating func byteSlice(_ length: Int) -> [UInt8] {
        let end = min(bytes.count, pos + length)
        let out = Array(bytes[pos..<end])
        pos = end
        return out
    }
}

enum MachOAuditParser {
    static let mhMagic: UInt32 = 0xFEEDFACE
    static let mhCigam: UInt32 = 0xCEFAEDFE
    static let mhMagic64: UInt32 = 0xFEEDFACF
    static let mhCigam64: UInt32 = 0xCFFAEDFE
    static let fatMagic: UInt32 = 0xCAFEBABE
    static let fatCigam: UInt32 = 0xBEBAFECA
    static let fatMagic64: UInt32 = 0xCAFEBABF
    static let fatCigam64: UInt32 = 0xBFBAFECA

    static let mhPIE: UInt32 = 0x200000
    static let mhNoHeapExecution: UInt32 = 0x1000000
    static let mhAllowStackExecution: UInt32 = 0x20000
    static let mhTwoLevel: UInt32 = 0x80
    static let mhWeakDefines: UInt32 = 0x8000
    static let lcReqDyld: UInt32 = 0x80000000

    struct MagicInfo {
        var kind: String
        var littleEndian: Bool
        var is64: Bool
    }

    static func detectMagic(_ bytes: [UInt8]) -> MagicInfo? {
        guard bytes.count >= 4 else { return nil }
        func be(_ i: Int) -> UInt32 {
            (UInt32(bytes[i]) << 24) | (UInt32(bytes[i + 1]) << 16) | (UInt32(bytes[i + 2]) << 8) | UInt32(bytes[i + 3])
        }
        let m = be(0)
        switch m {
        case fatMagic: return MagicInfo(kind: "fat", littleEndian: false, is64: false)
        case fatCigam: return MagicInfo(kind: "fat", littleEndian: true, is64: false)
        case fatMagic64: return MagicInfo(kind: "fat", littleEndian: false, is64: true)
        case fatCigam64: return MagicInfo(kind: "fat", littleEndian: true, is64: true)
        case mhMagic: return MagicInfo(kind: "macho", littleEndian: false, is64: false)
        case mhCigam: return MagicInfo(kind: "macho", littleEndian: true, is64: false)
        case mhMagic64: return MagicInfo(kind: "macho", littleEndian: false, is64: true)
        case mhCigam64: return MagicInfo(kind: "macho", littleEndian: true, is64: true)
        default: return nil
        }
    }

    static func parse(_ bytes: [UInt8]) -> MachOBinaryAudit? {
        guard let magic = detectMagic(bytes) else { return nil }
        if magic.kind == "fat" {
            var r = MachOByteReader(bytes: bytes, pos: 4, littleEndian: magic.littleEndian)
            let nfat = r.u32be()
            var archs: [(arch: String, offset: Int, size: Int)] = []
            for _ in 0..<min(Int(nfat), 32) {
                let cputype = r.u32be()
                let cpusubtype = r.u32be()
                let offset: UInt64
                let size: UInt64
                if magic.is64 {
                    offset = r.u64be()
                    size = r.u64be()
                    _ = r.u32be()
                    _ = r.u32be()
                } else {
                    offset = UInt64(r.u32be())
                    size = UInt64(r.u32be())
                    _ = r.u32be()
                }
                archs.append((archName(cputype, cpusubtype), Int(offset), Int(size)))
            }
            let slices = archs.compactMap { a -> MachOAuditSlice? in
                guard a.offset >= 0, a.size > 0, a.offset + a.size <= bytes.count else { return nil }
                return parseThin(bytes, base: a.offset, length: a.size)
            }
            return MachOBinaryAudit(type: "fat", archs: archs.map(\.arch), slices: slices)
        }
        guard let thin = parseThin(bytes, base: 0, length: bytes.count) else { return nil }
        return MachOBinaryAudit(type: "thin", archs: [thin.arch], slices: [thin])
    }

    static func archName(_ cputype: UInt32, _ cpusubtype: UInt32) -> String {
        let base: String
        switch cputype {
        case 0x07: base = "x86"
        case 0x07 | 0x01000000: base = "x86_64"
        case 0x0C: base = "arm"
        case 0x0C | 0x01000000: base = "arm64"
        case 0x0C | 0x02000000: base = "arm64_32"
        case 0x12: base = "ppc"
        default: return "unknown(0x" + String(cputype, radix: 16) + ")"
        }
        let sub = cpusubtype & 0x00FFFFFF
        if cputype == (0x0C | 0x01000000) {
            switch sub {
            case 0: return "arm64"
            case 1: return "arm64v8"
            case 2: return "arm64e"
            default: break
            }
        }
        if cputype == 0x0C, sub != 0 {
            return base + String(sub)
        }
        return base
    }

    static func formatVersion(_ v: UInt32) -> String? {
        guard v != 0 else { return nil }
        let major = (v >> 16) & 0xFFFF
        let minor = (v >> 8) & 0xFF
        let patch = v & 0xFF
        return patch != 0 ? "\(major).\(minor).\(patch)" : "\(major).\(minor)"
    }

    static func parseThin(_ bytes: [UInt8], base: Int, length: Int) -> MachOAuditSlice? {
        guard base + length <= bytes.count, length >= 32 else { return nil }
        let slice = Array(bytes[base..<(base + length)])
        guard let magic = detectMagic(slice), magic.kind == "macho" else { return nil }

        var r = MachOByteReader(bytes: slice, pos: 0, littleEndian: magic.littleEndian)
        _ = r.u32()
        let cputype = r.u32()
        let cpusubtype = r.u32()
        let fileType = r.u32()
        let ncmds = r.u32()
        _ = r.u32()
        let flags = r.u32()
        if magic.is64 {
            _ = r.u32()
        }

        var sliceInfo = MachOAuditSlice(
            arch: archName(cputype, cpusubtype),
            bits: magic.is64 ? 64 : 32,
            littleEndian: magic.littleEndian,
            cputype: cputype,
            cpusubtype: cpusubtype,
            fileType: fileType,
            flags: flags,
            ncmds: ncmds,
            segments: [],
            dylibs: [],
            rpaths: [],
            uuid: nil,
            platform: nil,
            minOS: nil,
            sdk: nil,
            sourceVersion: nil,
            encryption: AuditEncryptionInfo(present: false, cryptID: 0, cryptOffset: 0, cryptSize: 0),
            codeSignatureRef: nil,
            symtabRef: nil,
            importedSymbols: [],
            symbolCount: 0,
            codeDirectory: nil,
            entitlementsXML: nil,
            derEntitlementsSize: 0,
            cmsPresent: false
        )

        let is64 = magic.is64
        let lcReqMasked: UInt32 = ~lcReqDyld
        for _ in 0..<min(Int(ncmds), 4096) {
            let cmdPos = r.pos
            guard cmdPos + 8 <= slice.count else { break }
            let cmd = r.u32()
            let cmdsize = Int(r.u32())
            guard cmdsize >= 8, cmdPos + cmdsize <= slice.count else { break }
            let after = cmdPos + cmdsize

            switch cmd & lcReqMasked {
            case 0x01, 0x19:
                var seg = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let segname = seg.fixedString(16)
                let vmaddr = is64 ? seg.u64() : UInt64(seg.u32())
                let vmsize = is64 ? seg.u64() : UInt64(seg.u32())
                let fileoff = is64 ? seg.u64() : UInt64(seg.u32())
                let filesize = is64 ? seg.u64() : UInt64(seg.u32())
                let maxprot = seg.u32()
                let initprot = seg.u32()
                let nsects = Int(seg.u32())
                _ = seg.u32()
                var sectionNames: [String] = []
                for _ in 0..<min(nsects, 256) {
                    let sectname = seg.fixedString(16)
                    _ = seg.fixedString(16)
                    _ = is64 ? seg.u64() : UInt64(seg.u32())
                    _ = is64 ? seg.u64() : UInt64(seg.u32())
                    _ = seg.u32()
                    _ = seg.u32()
                    _ = seg.u32()
                    _ = seg.u32()
                    _ = seg.u32()
                    _ = seg.u32()
                    _ = seg.u32()
                    if is64 {
                        _ = seg.u32()
                    }
                    sectionNames.append(sectname)
                }
                sliceInfo.segments.append(MachOSegmentInfo(
                    name: segname, vmaddr: vmaddr, vmsize: vmsize, fileoff: fileoff,
                    filesize: filesize, initProt: initprot, maxProt: maxprot, sections: sectionNames
                ))
            case 0x1B:
                var u = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let raw = u.byteSlice(16)
                let hexStr = raw.map { String(format: "%02x", $0) }.joined()
                let parts = [hexStr.prefix(8), hexStr.dropFirst(8).prefix(4), hexStr.dropFirst(12).prefix(4), hexStr.dropFirst(16).prefix(4), hexStr.dropFirst(20)]
                sliceInfo.uuid = parts.joined(separator: "-").uppercased()
            case 0x0C, (0x18 & lcReqMasked), (0x1F & lcReqMasked), 0x20, (0x23 & lcReqMasked), 0x0D:
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let nameOff = Int(d.u32())
                _ = d.u32()
                _ = d.u32()
                _ = d.u32()
                if nameOff > 0, cmdPos + nameOff < after {
                    var n = MachOByteReader(bytes: slice, pos: cmdPos + nameOff, littleEndian: is64)
                    let name = n.nullTerminated(limit: after - (cmdPos + nameOff))
                    if (cmd & lcReqMasked) == 0x0D {
                        sliceInfo.dylibs.insert(name, at: 0)
                    } else {
                        sliceInfo.dylibs.append(name)
                    }
                }
            case (0x1C & lcReqMasked):
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let pathOff = Int(d.u32())
                if pathOff > 0, cmdPos + pathOff < after {
                    var n = MachOByteReader(bytes: slice, pos: cmdPos + pathOff, littleEndian: is64)
                    sliceInfo.rpaths.append(n.nullTerminated(limit: after - (cmdPos + pathOff)))
                }
            case 0x24, 0x25, 0x2F, 0x30:
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let version = d.u32()
                let sdkVersion = d.u32()
                sliceInfo.minOS = formatVersion(version) ?? sliceInfo.minOS
                sliceInfo.sdk = formatVersion(sdkVersion) ?? sliceInfo.sdk
                switch cmd {
                case 0x25: sliceInfo.platform = "iOS"
                case 0x24: sliceInfo.platform = "macOS"
                case 0x2F: sliceInfo.platform = "tvOS"
                case 0x30: sliceInfo.platform = "watchOS"
                default: break
                }
            case 0x32:
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let platform = d.u32()
                let minos = d.u32()
                let sdkVersion = d.u32()
                let ntools = Int(d.u32())
                sliceInfo.platform = platformName(platform)
                sliceInfo.minOS = formatVersion(minos) ?? sliceInfo.minOS
                sliceInfo.sdk = formatVersion(sdkVersion) ?? sliceInfo.sdk
                for _ in 0..<min(ntools, 8) {
                    _ = d.u32()
                    _ = d.u32()
                }
            case 0x2A:
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let v = d.u64()
                let a = (v >> 40) & 0xFFFFFF
                let b = (v >> 30) & 0x3FF
                let c = (v >> 20) & 0x3FF
                let dd = (v >> 10) & 0x3FF
                let e = v & 0x3FF
                sliceInfo.sourceVersion = [a, b, c, dd, e].map(String.init).joined(separator: ".")
            case 0x21, 0x2C:
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let cryptoff = d.u32()
                let cryptsize = d.u32()
                let cryptid = d.u32()
                if (cmd & lcReqMasked) == 0x2C {
                    _ = d.u32()
                }
                sliceInfo.encryption = AuditEncryptionInfo(
                    present: true,
                    cryptID: cryptid,
                    cryptOffset: UInt64(cryptoff),
                    cryptSize: UInt64(cryptsize)
                )
            case 0x1D:
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let dataoff = Int(d.u32())
                let datasize = Int(d.u32())
                sliceInfo.codeSignatureRef = MachODataRef(offset: dataoff, size: datasize)
            case 0x02:
                var d = MachOByteReader(bytes: slice, pos: cmdPos + 8, littleEndian: is64)
                let symoff = Int(d.u32())
                let nsyms = Int(d.u32())
                let stroff = Int(d.u32())
                let strsize = Int(d.u32())
                sliceInfo.symtabRef = MachOSymtabRef(symoff: symoff, nsyms: nsyms, stroff: stroff, strsize: strsize)
            default:
                break
            }
            r.pos = after
        }

        parseSymtab(slice, into: &sliceInfo)
        if let ref = sliceInfo.codeSignatureRef {
            parseCodeSignature(slice, ref: ref, into: &sliceInfo)
        }
        return sliceInfo
    }

    static func platformName(_ p: UInt32) -> String {
        switch p {
        case 1: return "macOS"
        case 2: return "iOS"
        case 3: return "tvOS"
        case 4: return "watchOS"
        case 5: return "bridgeOS"
        case 6: return "macCatalyst"
        case 7: return "iOSSimulator"
        case 8: return "tvOSSimulator"
        case 9: return "watchOSSimulator"
        case 10: return "driverKit"
        case 11: return "visionOS"
        default: return "platform_\(p)"
        }
    }

    static func parseSymtab(_ slice: [UInt8], into info: inout MachOAuditSlice) {
        guard let ref = info.symtabRef else { return }
        let entrySize = info.bits == 64 ? 16 : 12
        guard ref.symoff >= 0, ref.stroff >= 0, ref.strsize >= 0 else { return }
        guard ref.symoff + ref.nsyms * entrySize <= slice.count, ref.stroff + ref.strsize <= slice.count else { return }

        let le = info.littleEndian
        var imported = Set<String>()
        var external = Set<String>()
        let maxSyms = min(ref.nsyms, 100_000)
        for i in 0..<maxSyms {
            let off = ref.symoff + i * entrySize
            guard off + entrySize <= slice.count else { break }
            func readU32(_ p: Int) -> UInt32 {
                let a = UInt32(slice[p]) | (UInt32(slice[p + 1]) << 8) | (UInt32(slice[p + 2]) << 16) | (UInt32(slice[p + 3]) << 24)
                return le ? a : a.byteSwapped
            }
            let strx = Int(readU32(off))
            let type = slice[off + 4]
            if strx < ref.strsize {
                var end = ref.stroff + strx
                let limit = ref.stroff + ref.strsize
                while end < limit, slice[end] != 0, end - (ref.stroff + strx) < 1024 {
                    end += 1
                }
                let name = String(decoding: slice[(ref.stroff + strx)..<end], as: UTF8.self)
                let nType = type & 0x0E
                let nExt = type & 0x01
                let nStab = type & 0xE0
                if nStab == 0, nExt != 0, !name.isEmpty {
                    external.insert(name)
                    if nType == 0 {
                        imported.insert(name)
                    }
                }
            }
        }
        info.importedSymbols = Array(imported).sorted()
        info.symbolCount = ref.nsyms
    }

    static func parseCodeSignature(_ slice: [UInt8], ref: MachODataRef, into info: inout MachOAuditSlice) {
        guard ref.offset >= 0, ref.size > 0, ref.offset + ref.size <= slice.count else { return }
        let blob = Array(slice[ref.offset..<(ref.offset + ref.size)])
        var r = MachOByteReader(bytes: blob, pos: 0, littleEndian: false)
        let magic = r.u32be()
        guard magic == 0xFADE0CC0 || magic == 0xFADE0CC1 else { return }
        _ = r.u32be()
        let count = Int(r.u32be())
        for _ in 0..<min(count, 64) {
            let type = r.u32be()
            let slotOff = Int(r.u32be())
            guard slotOff > 0, slotOff + 8 <= blob.count else { continue }
            var s = MachOByteReader(bytes: blob, pos: slotOff, littleEndian: false)
            let m = s.u32be()
            let l = Int(s.u32be())
            guard l >= 8, slotOff + l <= blob.count else { continue }
            let data = Array(blob[(slotOff + 8)..<(slotOff + l)])

            switch m {
            case 0xFADE0C02:
                if let cd = parseCodeDirectory(blob, offset: slotOff, length: l) {
                    if type == 0 {
                        info.codeDirectory = cd
                    }
                }
            case 0xFADE7171:
                info.entitlementsXML = String(decoding: data, as: UTF8.self)
            case 0xFADE7172:
                info.derEntitlementsSize = data.count
            case 0xFADE0B01:
                info.cmsPresent = !data.isEmpty
            default:
                break
            }
        }
    }

    static func parseCodeDirectory(_ blob: [UInt8], offset: Int, length: Int) -> MachOCodeDirectory? {
        guard offset + length <= blob.count, length >= 40 else { return nil }
        var r = MachOByteReader(bytes: blob, pos: offset, littleEndian: false)
        _ = r.u32be()
        _ = r.u32be()
        let version = r.u32be()
        let flags = r.u32be()
        let hashOffset = r.u32be()
        let identOffset = r.u32be()
        _ = r.u32be()
        let nCodeSlots = r.u32be()
        _ = r.u32be()
        let hashSize = r.u8()
        let hashType = r.u8()
        let platform = r.u8()
        let pageSize = r.u8()
        _ = r.u32be()

        var teamOffset: UInt32 = 0
        var execSegFlags: UInt64 = 0
        if version >= 0x20100 {
            _ = r.u32be()
        }
        if version >= 0x20200 {
            teamOffset = r.u32be()
        }
        if version >= 0x20300 {
            _ = r.u32be()
            _ = r.u64be()
        }
        if version >= 0x20400 {
            _ = r.u64be()
            _ = r.u64be()
            execSegFlags = r.u64be()
        }

        var identifier = ""
        if Int(identOffset) > 0, Int(identOffset) < blob.count {
            var i = MachOByteReader(bytes: blob, pos: Int(identOffset), littleEndian: false)
            identifier = i.nullTerminated(limit: 512)
        }
        var teamID = ""
        if Int(teamOffset) > 0, Int(teamOffset) < blob.count {
            var t = MachOByteReader(bytes: blob, pos: Int(teamOffset), littleEndian: false)
            teamID = t.nullTerminated(limit: 64)
        }
        _ = hashOffset

        return MachOCodeDirectory(
            version: version,
            flags: flags,
            identifier: identifier,
            teamID: teamID,
            hashType: hashType,
            platform: platform,
            pageSize: pageSize > 0 ? (1 << Int(pageSize)) : 0,
            nCodeSlots: nCodeSlots,
            execSegFlags: execSegFlags
        )
    }

    static func mergedChecksec(_ slices: [MachOAuditSlice]) -> AuditChecksec? {
        guard let first = slices.first else { return nil }
        let flags = first.flags
        let imported = Set(slices.flatMap { $0.importedSymbols })
        let hasStackGuard = imported.contains("___stack_chk_guard") || imported.contains("___stack_chk_fail")
        let hasObjcRelease = imported.contains { n in
            n == "_objc_release" || n == "_objc_release_x0" || n == "_objc_release_x1" || n == "_objc_release_x2" || n == "_objc_release_x3"
        }
        let hasSwift = imported.contains { $0.hasPrefix("_swift_") || $0.hasPrefix("__swift_") }
        let hasARC = hasObjcRelease || imported.contains("_swift_release")
        let objc = imported.contains { $0.hasPrefix("_objc_") || $0.hasPrefix("_OBJC_") }
        let encrypted = slices.allSatisfy { $0.encryption.present && $0.encryption.cryptID != 0 }
        return AuditChecksec(
            pie: slices.allSatisfy { ($0.flags & mhPIE) != 0 },
            nxHeap: slices.allSatisfy { ($0.flags & mhNoHeapExecution) != 0 },
            nxStack: slices.allSatisfy { ($0.flags & mhAllowStackExecution) == 0 },
            allowsStackExec: !(slices.allSatisfy { ($0.flags & mhAllowStackExecution) == 0 }),
            stackCanary: hasStackGuard,
            arc: hasARC,
            objc: objc,
            swift: hasSwift,
            fairPlayEncrypted: encrypted,
            cryptID: Int(first.encryption.cryptID),
            twoLevelNamespace: (flags & mhTwoLevel) != 0,
            weakDefines: (flags & mhWeakDefines) != 0,
            codeSigned: slices.allSatisfy { $0.codeSignatureRef != nil },
            rpathCount: first.rpaths.count,
            symbolCount: first.symbolCount,
            importedCount: first.importedSymbols.count
        )
    }
}
