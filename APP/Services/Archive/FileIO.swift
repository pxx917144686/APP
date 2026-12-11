import Foundation
import CommonCrypto

final class MappedFile {
    private let base: UnsafeMutableRawPointer
    let size: Int64

    init?(path: String) {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_size > 0 else { return nil }
        size = Int64(st.st_size)
        let mapped = mmap(nil, Int(size), PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0)
        guard let m = mapped, Int(bitPattern: m) != -1 else { return nil }
        base = m
    }

    deinit {
        munmap(base, Int(size))
    }

    func pointer(at offset: Int64) -> UnsafeRawPointer? {
        guard offset >= 0, offset + 8 <= size else { return nil }
        return UnsafeRawPointer(base.advanced(by: Int(offset)))
    }

    func data(offset: Int64, length: Int) -> Data {
        let clampedOffset = max(0, min(offset, size))
        let clampedLength = Int(max(0, min(Int64(length), size - clampedOffset)))
        guard clampedLength > 0 else { return Data() }
        let start = UnsafeMutableRawPointer(base.advanced(by: Int(clampedOffset)))
        let map = self
        return Data(bytesNoCopy: start, count: clampedLength, deallocator: .custom({ _, _ in
            _ = map
        }))
    }
}

enum FileHash {
    static func sha256(file url: URL) throws -> (hex: String, size: Int64) {
        guard let map = MappedFile(path: url.path) else {
            throw CocoaError(.fileReadUnknown)
        }
        var context = CC_SHA256_CTX()
        CC_SHA256_Init(&context)

        let chunkSize = 4 * 1024 * 1024
        var offset: Int64 = 0
        while offset < map.size {
            let length = Int(min(Int64(chunkSize), map.size - offset))
            guard let ptr = map.pointer(at: offset) else {
                throw CocoaError(.fileReadUnknown)
            }
            _ = CC_SHA256_Update(&context, ptr, CC_LONG(length))
            offset += Int64(length)
        }

        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &context)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return (hex, map.size)
    }
}
