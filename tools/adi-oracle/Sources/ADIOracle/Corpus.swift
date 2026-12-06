import Foundation

struct CorpusEntry: Codable, Equatable {
    var function: String
    var seed: UInt64
    var inputs: [String: String]
    var outputs: [String: String]
    var errorCode: CInt
    var errorName: String
    var recordedAt: Date

    var inputHash: String { Self.sha256(of: inputs) }
    var outputHash: String { Self.sha256(of: outputs) }

    static func sha256(of dict: [String: String]) -> String {
        let joined = dict.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: "|")
        var hash: [UInt8] = []
        var h: UInt64 = 0xcbf29ce484222325
        for b in joined.utf8 {
            h = (h ^ UInt64(b)) &* 0x100000001b3
        }
        for shift in stride(from: 56, through: 0, by: -8) {
            hash.append(UInt8((h >> UInt64(shift)) & 0xff))
        }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}

struct Corpus: Codable {
    var libraryPath: String
    var platform: String
    var recordedAt: Date
    var entries: [CorpusEntry]

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decode(from data: Data) throws -> Corpus {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Corpus.self, from: data)
    }

    static func compare(_ a: Corpus, _ b: Corpus) -> [String] {
        var report: [String] = []
        let bIndex = Dictionary(uniqueKeysWithValues: b.entries.map { ($0.function + "#" + String($0.seed), $0) })
        for entry in a.entries {
            let key = entry.function + "#" + String(entry.seed)
            guard let other = bIndex[key] else {
                report.append("⚠️ \(key): 语料 B 缺失")
                continue
            }
            if entry.inputHash != other.inputHash {
                report.append("❌ \(key): 输入不一致（种子相同但输入漂移）")
            } else if entry.errorCode != other.errorCode {
                report.append("❌ \(key): 错误码 \(entry.errorName) vs \(other.errorName)")
            } else if entry.outputHash != other.outputHash {
                report.append("❌ \(key): 输出逐字节不一致")
            } else {
                report.append("✅ \(key): 一致")
            }
        }
        return report
    }
}

struct SeededInput {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }

    mutating func bytes(_ count: Int) -> Data {
        Data((0..<count).map { _ in UInt8(next() & 0xff) })
    }

    mutating func machineIdentifier() -> Data {
        bytes(16)
    }

    mutating func clientInfo() -> Data {
        let base = "{\"computerName\":\"ADIKit-Oracle\",\"osVersion\":\"15.0\",\"build\":\"oracle\"}"
        var data = Data(base.utf8)
        data.append(next().littleEndianData)
        return data
    }
}

extension UInt64 {
    var littleEndianData: Data {
        withUnsafeBytes(of: littleEndian) { Data($0) }
    }
}
