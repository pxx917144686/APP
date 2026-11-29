import Foundation
import CryptoKit
import Compression

struct PatchManifest: Codable {
    struct Item: Codable {
        let path: String
        let op: String
        let type: String
        let mode: UInt16
        let size: Int64
        let sha256: String
        let baseSize: Int64?
        let baseSHA256: String?
        let offset: Int64
        let length: Int64
    }

    let schema: Int
    let from: String
    let to: String
    let baseSize: Int64
    let targetSize: Int64
    let blockSize: Int
    let blob: String
    let blobSize: Int64
    let blobSHA256: String
    let compression: String?
    let rawBlobSize: Int64?
    let files: [Item]

    enum Compression {
        static let deflate = "deflate"
    }

    enum Op {
        static let same = "same"
        static let patch = "patch"
        static let add = "add"
    }

    enum Kind {
        static let file = "file"
        static let symlink = "symlink"
    }
}

enum FileDelta {
    enum Failure: LocalizedError {
        case badMagic
        case truncated
        case sourceMissing
        case hashMismatch
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .badMagic: return "补丁段标识错误"
            case .truncated: return "补丁数据被截断"
            case .sourceMissing: return "旧版本文件缺失"
            case .hashMismatch: return "文件校验失败"
            case .writeFailed: return "写入失败"
            }
        }
    }

    static let magic: UInt32 = 0x4150_5044
    static let copyTag: UInt8 = 0x01
    static let dataTag: UInt8 = 0x02

    enum Deflate {
        enum Failure: LocalizedError {
            case initFailed
            case readFailed
            case writeFailed

            var errorDescription: String? {
                switch self {
                case .initFailed: return "压缩流初始化失败"
                case .readFailed: return "补丁数据读取失败"
                case .writeFailed: return "补丁数据解压失败"
                }
            }
        }

        static func compress(file: URL, to destination: URL) throws {
            try run(COMPRESSION_STREAM_ENCODE, source: file, destination: destination)
        }

        static func decompress(file: URL, to destination: URL) throws {
            try run(COMPRESSION_STREAM_DECODE, source: file, destination: destination)
        }

        private static func run(
            _ operation: compression_stream_operation,
            source: URL,
            destination: URL
        ) throws {
            let fm = FileManager.default
            if fm.fileExists(atPath: destination.path) {
                try? fm.removeItem(at: destination)
            }
            guard fm.createFile(atPath: destination.path, contents: nil),
                  let reader = try? FileHandle(forReadingFrom: source),
                  let writer = try? FileHandle(forWritingTo: destination) else {
                throw Failure.writeFailed
            }
            defer {
                try? reader.close()
                try? writer.close()
            }

            let bufferSize = 1 << 16
            let sourceBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            defer {
                sourceBuffer.deallocate()
                destinationBuffer.deallocate()
            }

            var stream = compression_stream(
                dst_ptr: destinationBuffer,
                dst_size: 0,
                src_ptr: UnsafePointer(sourceBuffer),
                src_size: 0,
                state: nil
            )
            guard compression_stream_init(&stream, operation, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                throw Failure.initFailed
            }
            defer { compression_stream_destroy(&stream) }

            var reachedEnd = false
            while true {
                if stream.src_size == 0 && !reachedEnd {
                    let chunk = reader.readData(ofLength: bufferSize)
                    if chunk.isEmpty {
                        reachedEnd = true
                    } else {
                        chunk.copyBytes(to: sourceBuffer, count: chunk.count)
                        stream.src_ptr = UnsafePointer(sourceBuffer)
                        stream.src_size = chunk.count
                    }
                }

                stream.dst_ptr = destinationBuffer
                stream.dst_size = bufferSize

                let flags = reachedEnd ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                let status = compression_stream_process(&stream, flags)
                guard status == COMPRESSION_STATUS_OK || status == COMPRESSION_STATUS_END else {
                    throw Failure.writeFailed
                }

                let produced = bufferSize - stream.dst_size
                if produced > 0 {
                    writer.write(Data(bytes: destinationBuffer, count: produced))
                }

                if status == COMPRESSION_STATUS_END { break }
                if reachedEnd && produced == 0 && stream.src_size == 0 { break }
            }

            try? writer.synchronize()
        }
    }

    static func apply(
        blob: URL,
        offset: Int64,
        length: Int64,
        base: URL?,
        output: URL,
        expectedSHA256: String
    ) throws {
        guard length >= 0, offset >= 0 else { throw Failure.truncated }
        let handle = try FileHandle(forReadingFrom: blob)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        guard let section = try handle.read(upToCount: Int(length)), Int64(section.count) == length else {
            throw Failure.truncated
        }
        try apply(section: section, base: base, output: output, expectedSHA256: expectedSHA256)
    }

    static func apply(
        section: Data,
        base: URL?,
        output: URL,
        expectedSHA256: String
    ) throws {
        var reader = Reader(data: section)
        guard try reader.u32() == magic else { throw Failure.badMagic }
        let count = try reader.varint()
        guard count >= 0 else { throw Failure.truncated }

        let fm = FileManager.default
        let parent = output.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        if fm.fileExists(atPath: output.path) {
            try? fm.removeItem(at: output)
        }
        guard fm.createFile(atPath: output.path, contents: nil) else { throw Failure.writeFailed }

        let writer = try FileHandle(forWritingTo: output)
        defer { try? writer.close() }

        var source: FileHandle?
        if let base {
            guard fm.fileExists(atPath: base.path) else { throw Failure.sourceMissing }
            source = try FileHandle(forReadingFrom: base)
        }
        defer { try? source?.close() }

        for _ in 0..<count {
            let tag = try reader.u8()
            switch tag {
            case copyTag:
                let start = try reader.varint()
                let size = try reader.varint()
                guard let source, start >= 0, size >= 0 else { throw Failure.sourceMissing }
                try source.seek(toOffset: UInt64(start))
                var remaining = size
                while remaining > 0 {
                    let want = Int(min(remaining, 262_144))
                    guard let chunk = try source.read(upToCount: want), !chunk.isEmpty else {
                        throw Failure.truncated
                    }
                    try writer.write(contentsOf: chunk)
                    remaining -= Int64(chunk.count)
                }
            case dataTag:
                let size = try reader.varint()
                guard size >= 0 else { throw Failure.truncated }
                let bytes = try reader.bytes(Int(size))
                try writer.write(contentsOf: bytes)
            default:
                throw Failure.truncated
            }
        }

        try writer.synchronize()

        guard try sha256(file: output) == expectedSHA256 else { throw Failure.hashMismatch }
    }

    static func sha256(file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            guard let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    struct Reader {
        private let data: Data
        private var index: Int

        init(data: Data) {
            self.data = data
            self.index = 0
        }

        mutating func u8() throws -> UInt8 {
            guard index < data.count else { throw Failure.truncated }
            let value = data[data.startIndex + index]
            index += 1
            return value
        }

        mutating func u32() throws -> UInt32 {
            let bytes = try self.bytes(4)
            return UInt32(bytes[bytes.startIndex])
                | (UInt32(bytes[bytes.startIndex + 1]) << 8)
                | (UInt32(bytes[bytes.startIndex + 2]) << 16)
                | (UInt32(bytes[bytes.startIndex + 3]) << 24)
        }

        mutating func varint() throws -> Int64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                let byte = try u8()
                result |= UInt64(byte & 0x7f) << shift
                if byte & 0x80 == 0 { break }
                shift += 7
                if shift > 63 { throw Failure.truncated }
            }
            return Int64(bitPattern: result)
        }

        mutating func bytes(_ count: Int) throws -> Data {
            guard count >= 0, index + count <= data.count else { throw Failure.truncated }
            let start = data.startIndex + index
            index += count
            return data.subdata(in: start..<(start + count))
        }
    }

    enum Writer {
        static func u32(_ value: UInt32, into data: inout Data) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }

        static func varint(_ value: Int64, into data: inout Data) {
            var remaining = UInt64(bitPattern: value)
            repeat {
                var byte = UInt8(remaining & 0x7f)
                remaining >>= 7
                if remaining != 0 { byte |= 0x80 }
                data.append(byte)
            } while remaining != 0
        }
    }
}
