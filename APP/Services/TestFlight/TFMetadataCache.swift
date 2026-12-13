import Foundation

enum TFMetadataCache {
    struct Entry: Codable {
        let result: iTunesSearchResult
        let savedAt: Double
    }

    static let ttl: TimeInterval = 7 * 24 * 3600

    private static var directory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("TestFlight", isDirectory: true)
    }

    private static var fileURL: URL {
        directory.appendingPathComponent("metadata.json")
    }

    static func load() -> [String: Entry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        do {
            return try JSONDecoder().decode([String: Entry].self, from: data)
        } catch {
            return [:]
        }
    }

    static func save(_ entries: [String: Entry]) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                              ofItemAtPath: fileURL.path)
    }

    static func isFresh(_ entry: Entry) -> Bool {
        Date().timeIntervalSince1970 - entry.savedAt < ttl
    }
}
