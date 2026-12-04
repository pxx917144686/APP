import Foundation
import ZIPFoundation

enum IncrementalPackager {
    enum PackError: LocalizedError {
        case unsupportedArchive
        case emptyArchive
        case ioFailure

        var errorDescription: String? {
            switch self {
            case .unsupportedArchive: return "inc_err_pack_unsupported".localized
            case .emptyArchive: return "inc_err_pack_empty".localized
            case .ioFailure: return "inc_err_pack_io".localized
            }
        }
    }

    struct EntryInfo {
        let path: String
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let method: UInt16
    }

    private struct Record {
        let name: String
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let method: UInt16
        let localOffset: Int64
    }

    private static let centralHeaderSize = 46

    static func entries(of url: URL) throws -> [EntryInfo] {
        guard let archive = try? Archive(url: url, accessMode: .read, pathEncoding: nil) else {
            throw PackError.unsupportedArchive
        }
        var result: [EntryInfo] = []
        for entry in archive where entry.type != .directory {
            result.append(
                EntryInfo(
                    path: entry.path,
                    crc32: entry.checksum,
                    compressedSize: UInt32(clamping: entry.compressedSize),
                    uncompressedSize: UInt32(clamping: entry.uncompressedSize),
                    method: 0
                )
            )
        }
        return result
    }

    static func crc32(file url: URL) -> (crc: UInt32, size: Int64)? {
        var crc: UInt32 = 0
        var size: UInt64 = 0
        let status = url.path.withCString { path in
            fp_crc32_file(path, &crc, &size)
        }
        guard status == 0 else { return nil }
        return (crc, Int64(size))
    }

    static func verify(_ url: URL) -> Bool {
        guard let (_, _, count, data) = try? readCentralDirectory(url), count > 0 else { return false }
        guard let records = try? parseRecords(data), records.count == count else { return false }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        for record in records {
            guard record.localOffset >= 0, UInt64(record.localOffset) + 30 <= size else { return false }
            guard (try? handle.seek(toOffset: UInt64(record.localOffset))) != nil,
                  let head = try? handle.read(upToCount: 4),
                  head.count == 4 else { return false }
            let signature = head.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            guard signature == 0x0403_4B50 else { return false }
        }
        return true
    }

    static func pack(
        workRoot: URL,
        baseIPA: URL,
        unchanged: Set<String>,
        output: URL,
        progress: (Double) -> Void
    ) throws {
        let fm = FileManager.default
        let (_, _, cdCount, cdData) = try readCentralDirectory(baseIPA)
        guard cdCount > 0 else { throw PackError.emptyArchive }

        let records = try parseRecords(cdData)
        guard records.count == cdCount else { throw PackError.unsupportedArchive }

        let files = try enumerateFiles(workRoot)
        guard !files.isEmpty else { throw PackError.emptyArchive }
        let fileSet = Set(files)

        if fm.fileExists(atPath: output.path) {
            try? fm.removeItem(at: output)
        }

        let baseFD = open(baseIPA.path, O_RDONLY)
        guard baseFD >= 0 else { throw PackError.ioFailure }
        defer { close(baseFD) }

        guard let writer = output.path.withCString({ fp_zipwriter_open($0) }) else {
            throw PackError.ioFailure
        }

        var keep: Set<String> = []
        var keptRecords: [Record] = []
        var directories: Set<String> = []

        for record in records {
            if record.name.hasSuffix("/") {
                if files.contains(where: { $0.hasPrefix(record.name) }) {
                    directories.insert(record.name)
                }
                continue
            }
            if fileSet.contains(record.name), unchanged.contains(record.name) {
                keep.insert(record.name)
                keptRecords.append(record)
            }
        }

        for path in files {
            var components = path.split(separator: "/").map(String.init)
            guard components.count > 1 else { continue }
            components.removeLast()
            var prefix = ""
            for component in components {
                prefix += component + "/"
                directories.insert(prefix)
            }
        }

        var closed = false
        do {
            let now = Int64(Date().timeIntervalSince1970)
            for directory in directories.sorted() {
                let status = directory.withCString { fp_zipwriter_add_dir(writer, $0, 0o755, now) }
                guard status == 0 else { throw PackError.ioFailure }
            }

            for record in keptRecords {
                try Task.checkCancellation()
                let headerLength = try localHeaderLength(fd: baseFD, record: record)
                let fileURL = workRoot.appendingPathComponent(record.name)
                let attributes = try? fm.attributesOfItem(atPath: fileURL.path)
                let isLink = (try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
                let mode: UInt32 = isLink
                    ? 0o120777
                    : ((attributes?[.posixPermissions] as? NSNumber)?.uint32Value ?? 0o644)
                let mtime = Int64(((attributes?[.modificationDate] as? Date) ?? Date()).timeIntervalSince1970)
                let status = record.name.withCString { name in
                    fp_zipwriter_add_raw(
                        writer,
                        name,
                        Int32(record.method),
                        record.crc32,
                        UInt64(record.uncompressedSize),
                        baseFD,
                        UInt64(record.localOffset + headerLength),
                        UInt64(record.compressedSize),
                        mode,
                        mtime
                    )
                }
                guard status == 0 else { throw PackError.ioFailure }
            }

            let total = max(files.count, 1)
            for (index, path) in files.enumerated() {
                try Task.checkCancellation()
                if keep.contains(path) { continue }

                let fileURL = workRoot.appendingPathComponent(path)
                let isLink = (try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
                let attributes = try fm.attributesOfItem(atPath: fileURL.path)
                let mtime = Int64(((attributes[.modificationDate] as? Date) ?? Date()).timeIntervalSince1970)

                let status: Int32
                if isLink {
                    let target = try fm.destinationOfSymbolicLink(atPath: fileURL.path)
                    let data = Data(target.utf8)
                    status = path.withCString { name in
                        data.withUnsafeBytes { raw in
                            fp_zipwriter_add_data(writer, name, raw.baseAddress, Int32(raw.count), 0o120777, mtime)
                        }
                    }
                } else {
                    let mode = (attributes[.posixPermissions] as? NSNumber)?.uint32Value ?? 0o644
                    status = path.withCString { name in
                        fileURL.path.withCString { source in
                            fp_zipwriter_add_file(writer, name, source, mode, mtime, 1)
                        }
                    }
                }
                guard status == 0 else { throw PackError.ioFailure }

                if index % 16 == 0 {
                    progress(Double(index + 1) / Double(total))
                }
            }

            var errorBuffer = [CChar](repeating: 0, count: 256)
            let closeStatus = fp_zipwriter_close(writer, &errorBuffer, Int32(errorBuffer.count))
            closed = true
            guard closeStatus == 0 else { throw PackError.ioFailure }
        } catch {
            if !closed {
                fp_zipwriter_abort(writer)
            }
            try? fm.removeItem(at: output)
            throw error
        }

        progress(1)
    }

    private static func localHeaderLength(fd: Int32, record: Record) throws -> Int64 {
        var header = [UInt8](repeating: 0, count: 30)
        let read = pread(fd, &header, 30, off_t(record.localOffset))
        guard read == 30 else { throw PackError.unsupportedArchive }
        let signature = UInt32(header[0])
            | (UInt32(header[1]) << 8)
            | (UInt32(header[2]) << 16)
            | (UInt32(header[3]) << 24)
        guard signature == 0x0403_4B50 else { throw PackError.unsupportedArchive }
        let nameLength = Int(UInt16(header[26]) | (UInt16(header[27]) << 8))
        let extraLength = Int(UInt16(header[28]) | (UInt16(header[29]) << 8))
        return Int64(30 + nameLength + extraLength)
    }

    private static func readCentralDirectory(_ url: URL) throws -> (Int64, Int64, Int, Data) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = Int64(try handle.seekToEnd())
        guard size > 22 else { throw PackError.unsupportedArchive }

        let window = min(size, 1_048_576)
        try handle.seek(toOffset: UInt64(size - window))
        guard let tail = try handle.read(upToCount: Int(window)), tail.count == Int(window) else {
            throw PackError.unsupportedArchive
        }

        var index = tail.count - 22
        var found: Int? = nil
        while index >= 0 {
            if readU32(tail, index) == 0x0605_4B50 {
                found = index
                break
            }
            index -= 1
        }
        guard let eocd = found else { throw PackError.unsupportedArchive }
        if eocd >= 20, readU32(tail, eocd - 20) == 0x0706_4B50 {
            throw PackError.unsupportedArchive
        }

        let count = Int(readU16(tail, eocd + 10))
        let cdSize = Int64(readU32(tail, eocd + 12))
        let cdOffset = Int64(readU32(tail, eocd + 16))
        guard cdOffset >= 0, cdSize > 0, cdOffset + cdSize <= size else {
            throw PackError.unsupportedArchive
        }

        try handle.seek(toOffset: UInt64(cdOffset))
        guard let data = try handle.read(upToCount: Int(cdSize)), data.count == Int(cdSize) else {
            throw PackError.unsupportedArchive
        }
        return (cdOffset, cdSize, count, data)
    }

    private static func parseRecords(_ data: Data) throws -> [Record] {
        var records: [Record] = []
        var index = 0
        while index + centralHeaderSize <= data.count {
            guard readU32(data, index) == 0x0201_4B50 else { break }
            let nameLength = Int(readU16(data, index + 28))
            let extraLength = Int(readU16(data, index + 30))
            let commentLength = Int(readU16(data, index + 32))
            let length = centralHeaderSize + nameLength + extraLength + commentLength
            guard index + length <= data.count else { throw PackError.unsupportedArchive }
            let nameStart = data.startIndex + index + centralHeaderSize
            let name = String(decoding: data[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            records.append(
                Record(
                    name: name,
                    crc32: readU32(data, index + 16),
                    compressedSize: readU32(data, index + 20),
                    uncompressedSize: readU32(data, index + 24),
                    method: readU16(data, index + 10),
                    localOffset: Int64(readU32(data, index + 42))
                )
            )
            index += length
        }
        return records
    }

    private static func enumerateFiles(_ root: URL) throws -> [String] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [],
            errorHandler: nil
        ) else { return [] }
        var files: [String] = []
        let prefix = root.standardizedFileURL.path
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink != true, values?.isDirectory == true { continue }
            let full = url.standardizedFileURL.path
            guard full.hasPrefix(prefix + "/") else { continue }
            files.append(String(full.dropFirst(prefix.count + 1)))
        }
        return files.sorted()
    }

    private static func readU16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset + 2 <= data.count else { return 0 }
        let base = data.startIndex + offset
        return UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
    }

    private static func readU32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB8_8320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    static func update(_ seed: UInt32, _ bytes: UnsafeRawBufferPointer) -> UInt32 {
        var value = seed ^ 0xFFFF_FFFF
        for byte in bytes {
            value = table[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8)
        }
        return value ^ 0xFFFF_FFFF
    }
}
