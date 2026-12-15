import Foundation

struct SigningHistoryRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let date: Date
    let inputName: String
    let outputName: String
    let bundleId: String
    let version: String
    let displayName: String
    let certificateName: String?
    let profileName: String?
    let profileExpiresAt: Date?
    let injectionNames: [String]
    var certificateID: UUID? = nil
    var profileID: UUID? = nil
    var sourceFileName: String? = nil
    var isHidden: Bool? = nil
}

@MainActor
final class SigningHistoryStore: ObservableObject {
    static let shared = SigningHistoryStore()

    @Published private(set) var records: [SigningHistoryRecord] = []
    @Published private(set) var cachedTotalBytes: Int64 = 0

    private let signedDirectory: URL
    private let sourcesDirectory: URL

    private init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let signingDirectory = documents.appendingPathComponent("Signing", isDirectory: true)
        signedDirectory = SigningStore.shared.signedOutputDirectory
        sourcesDirectory = signingDirectory.appendingPathComponent("RefreshSources", isDirectory: true)
        try? FileManager.default.createDirectory(at: sourcesDirectory, withIntermediateDirectories: true)
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let loaded = self.computeLoadedRecords(previousOutputNames: [])
            await MainActor.run {
                self.records = loaded
                self.save()
            }
        }
    }

    func refresh() {
        load()
    }

    func outputURL(for record: SigningHistoryRecord) -> URL {
        signedDirectory.appendingPathComponent(record.outputName)
    }

    func retainedSourceURL(for record: SigningHistoryRecord) -> URL? {
        guard let sourceFileName = record.sourceFileName, !sourceFileName.isEmpty else { return nil }
        let url = sourcesDirectory.appendingPathComponent(sourceFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func hasRetainedSource(for record: SigningHistoryRecord) -> Bool {
        retainedSourceURL(for: record) != nil
    }

    func fileExists(for record: SigningHistoryRecord) -> Bool {
        FileManager.default.fileExists(atPath: outputURL(for: record).path)
    }

    var totalBytes: Int64 { cachedTotalBytes }

    @discardableResult
    func append(
        inputName: String,
        outputName: String,
        bundleId: String,
        version: String,
        displayName: String,
        certificateName: String?,
        profileName: String?,
        profileExpiresAt: Date?,
        injectionNames: [String],
        certificateID: UUID? = nil,
        profileID: UUID? = nil
    ) -> SigningHistoryRecord {
        if let index = records.firstIndex(where: { $0.outputName == outputName }) {
            let stale = records.remove(at: index)
            if let source = retainedSourceURL(for: stale) {
                try? FileManager.default.removeItem(at: source)
            }
        }
        let record = SigningHistoryRecord(
            id: UUID(),
            date: Date(),
            inputName: inputName,
            outputName: outputName,
            bundleId: bundleId,
            version: version,
            displayName: displayName,
            certificateName: certificateName,
            profileName: profileName,
            profileExpiresAt: profileExpiresAt,
            injectionNames: injectionNames,
            certificateID: certificateID,
            profileID: profileID
        )
        records.insert(record, at: 0)
        save()
        return record
    }

    func setHidden(_ record: SigningHistoryRecord, hidden: Bool) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index].isHidden = hidden
        save()
    }

    func delete(_ record: SigningHistoryRecord) -> Bool {
        let url = outputURL(for: record)
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                return false
            }
        }
        if let source = retainedSourceURL(for: record) {
            try? FileManager.default.removeItem(at: source)
        }
        records.removeAll { $0.id == record.id }
        save()
        return true
    }

    func retainSource(from sourceURL: URL, for recordID: UUID) {
        let destination = sourcesDirectory.appendingPathComponent("\(recordID.uuidString).ipa")
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            if let index = records.firstIndex(where: { $0.id == recordID }) {
                records[index].sourceFileName = destination.lastPathComponent
                save()
            }
            return
        }
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        Task.detached(priority: .utility) {
            defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.copyItem(at: sourceURL, to: destination)
            } catch {
                return
            }
            await MainActor.run {
                guard let index = self.records.firstIndex(where: { $0.id == recordID }) else { return }
                self.records[index].sourceFileName = destination.lastPathComponent
                self.save()
            }
        }
    }

    private struct LegacyEnvelope: Decodable {
        let schemaVersion: Int?
        let payload: [SigningHistoryRecord]
    }

    nonisolated private static func decodeLegacy(_ data: Data) -> [SigningHistoryRecord]? {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(LegacyEnvelope.self, from: data) {
            return envelope.payload
        }
        return try? decoder.decode([SigningHistoryRecord].self, from: data)
    }

    private func load() {
        let previousNames = records.map(\.outputName)
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let loaded = self.computeLoadedRecords(previousOutputNames: previousNames)
            await MainActor.run {
                let changed = loaded.map(\.outputName) != previousNames
                self.records = loaded
                if changed {
                    self.save()
                } else {
                    self.recalculateTotalBytes()
                }
            }
        }
    }

    nonisolated private func computeLoadedRecords(previousOutputNames: [String]) -> [SigningHistoryRecord] {
        var loaded: [SigningHistoryRecord] = []
        if SigningDatabase.isEmpty(collection: "history"),
           let legacy = SigningDatabase.legacyJSON(
               named: "history.json",
               in: signedDirectory.deletingLastPathComponent()
           ),
           let decoded = Self.decodeLegacy(legacy) {
            loaded = decoded
            SigningDatabase.save(
                decoded,
                collection: "history",
                key: { $0.id.uuidString },
                sort: { $0.date.timeIntervalSinceReferenceDate }
            )
            SigningDatabase.markMigrated(
                filename: "history.json",
                in: signedDirectory.deletingLastPathComponent()
            )
        } else if let decoded = SigningDatabase.load(
            SigningHistoryRecord.self,
            collection: "history"
        ) {
            loaded = decoded
        }

        let existingNames = Set(loaded.map(\.outputName))
        if let files = try? FileManager.default.contentsOfDirectory(
            at: signedDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            for url in files where url.pathExtension.lowercased() == "ipa" {
                guard !existingNames.contains(url.lastPathComponent) else { continue }
                let info = try? SigningIPAInfo.read(url: url)
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                loaded.append(
                    SigningHistoryRecord(
                        id: UUID(),
                        date: modified,
                        inputName: url.lastPathComponent,
                        outputName: url.lastPathComponent,
                        bundleId: info?.bundleIdentifier ?? "",
                        version: info?.version ?? "",
                        displayName: info?.displayName ?? url.deletingPathExtension().lastPathComponent,
                        certificateName: nil,
                        profileName: nil,
                        profileExpiresAt: nil,
                        injectionNames: [],
                    )
                )
            }
        }

        let sorted = loaded.sorted { $0.date > $1.date }
        return sorted
    }

    private func save() {
        SigningDatabase.save(
            records,
            collection: "history",
            key: { $0.id.uuidString },
            sort: { $0.date.timeIntervalSinceReferenceDate }
        )
        recalculateTotalBytes()
    }

    private func recalculateTotalBytes() {
        let paths = records.map { outputURL(for: $0).path }
        guard !paths.isEmpty else {
            if cachedTotalBytes != 0 { cachedTotalBytes = 0 }
            return
        }
        Task.detached(priority: .utility) {
            var total: Int64 = 0
            for path in paths {
                total += (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
            }
            let result = total
            await MainActor.run { [weak self] in
                self?.cachedTotalBytes = result
            }
        }
    }
}
