import Foundation
import ZIPFoundation

struct ZipEntry {
    let filename: String
    let isDirectory: Bool
    let compressedSize: Int
    let uncompressedSize: Int
}

final class ZipReader {
    private let archive: Archive
    private let records: [String: Entry]
    let entries: [ZipEntry]

    init?(url: URL) {
        guard let archive = try? Archive(url: url, accessMode: .read, pathEncoding: nil) else {
            return nil
        }

        var entries: [ZipEntry] = []
        var records: [String: Entry] = [:]

        for record in archive {
            entries.append(
                ZipEntry(
                    filename: record.path,
                    isDirectory: record.type == .directory,
                    compressedSize: Int(record.compressedSize),
                    uncompressedSize: Int(record.uncompressedSize)
                )
            )
            records[record.path] = record
        }

        guard !entries.isEmpty else { return nil }

        self.archive = archive
        self.records = records
        self.entries = entries
    }

    var entire: [String] { entries.map(\.filename) }

    func entry(named name: String) -> ZipEntry? {
        entries.first { $0.filename == name }
    }

    func uncompressedSize(named name: String) -> Int? {
        records[name].map { Int($0.uncompressedSize) }
    }

    func data(for entry: ZipEntry) -> Data? {
        data(named: entry.filename)
    }

    func data(named name: String) -> Data? {
        guard let record = records[name], record.type != .directory else { return nil }

        var output = Data()
        output.reserveCapacity(Int(record.uncompressedSize))

        do {
            _ = try archive.extract(record, skipCRC32: false) { chunk in
                output.append(chunk)
            }
        } catch {
            return nil
        }

        return output
    }

    func prefix(named name: String, maxBytes: Int) -> Data? {
        guard maxBytes > 0, let record = records[name], record.type != .directory else { return nil }

        var output = Data()
        output.reserveCapacity(min(maxBytes, Int(record.uncompressedSize)))

        do {
            _ = try archive.extract(record, skipCRC32: true) { chunk in
                let remaining = maxBytes - output.count
                guard remaining > 0 else { throw ZipPrefixComplete() }
                output.append(chunk.prefix(remaining))
                if output.count >= maxBytes { throw ZipPrefixComplete() }
            }
        } catch is ZipPrefixComplete {
            return output
        } catch {
            return output.isEmpty ? nil : output
        }

        return output.isEmpty ? nil : output
    }
}

private struct ZipPrefixComplete: Error {}

enum ZipWriter {
    @discardableResult
    static func add(_ files: [(path: String, data: Data)], to url: URL) -> Bool {
        do {
            let archive = try Archive(url: url, accessMode: .update)

            for (path, data) in files {
                if let existing = archive[path] {
                    try archive.remove(existing)
                }
                try archive.addEntry(
                    with: path,
                    type: .file,
                    uncompressedSize: Int64(data.count),
                    compressionMethod: .deflate
                ) { position, size in
                    let start = Int(position)
                    let end = min(start + size, data.count)
                    guard start < end else { return Data() }
                    return data.subdata(in: start..<end)
                }
            }

            return true
        } catch {
            return false
        }
    }
}
