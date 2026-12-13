import Foundation
import Combine

enum DecryptStatus: String, Codable {
    case completed
    case pending
    case blocked
    case failed
}

struct DecryptRecord: Identifiable, Codable {
    let id: UUID
    let name: String
    var appName: String
    var bundleIdentifier: String
    var binaryCount: Int
    var encryptedCount: Int
    var status: DecryptStatus
    var message: String?
    var outputPath: String?
    var sourcePath: String?
    let createdAt: Date

    var isCompleted: Bool { status == .completed }
}

struct DecryptScanResult {
    let binaryCount: Int
    let encryptedCount: Int
    let appName: String
    let bundleIdentifier: String
}

@MainActor
final class DecryptStore: ObservableObject {
    static let shared = DecryptStore()

    @Published private(set) var records: [DecryptRecord] = []

    private let fileManager = FileManager.default

    var decryptedDirectory: URL {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Decrypted", isDirectory: true)
    }

    private var indexURL: URL {
        decryptedDirectory.appendingPathComponent("index.json")
    }

    private init() {
        try? fileManager.createDirectory(at: decryptedDirectory, withIntermediateDirectories: true)
        load()
    }

    func upsert(_ record: DecryptRecord) {
        if let index = records.firstIndex(where: { $0.id == record.id }) {
            records[index] = record
        } else {
            records.insert(record, at: 0)
        }
        save()
    }

    func remove(id: UUID) {
        if let record = records.first(where: { $0.id == id }),
           let path = record.outputPath {
            try? fileManager.removeItem(atPath: path)
        }
        records.removeAll { $0.id == id }
        save()
    }

    func record(forIPAPath path: String) -> DecryptRecord? {
        records.first { $0.name == URL(fileURLWithPath: path).lastPathComponent && $0.isCompleted }
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DecryptRecord].self, from: data) else {
            return
        }
        records = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}

enum DecryptService {
    static func scan(ipaPath: String) -> DecryptScanResult? {
        let manager = FileManager.default
        let ipaURL = URL(fileURLWithPath: ipaPath)
        let workDirectory = manager.temporaryDirectory
            .appendingPathComponent("dcscan-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: workDirectory) }
        try? manager.createDirectory(at: workDirectory, withIntermediateDirectories: true)

        var errBuf = [CChar](repeating: 0, count: 512)
        let status = ipaURL.path.withCString { source in
            workDirectory.path.withCString { destination in
                fp_zip_unpack(source, destination, &errBuf, Int32(errBuf.count))
            }
        }
        guard status == 0 else { return nil }

        var binaries = 0
        var encrypted = 0
        var appName = ipaURL.deletingPathExtension().lastPathComponent
        var bundleIdentifier = ""

        if let payload = try? manager.contentsOfDirectory(atPath: workDirectory.appendingPathComponent("Payload").path),
           let appBundle = payload.first(where: { $0.hasSuffix(".app") }) {
            appName = String(appBundle.dropLast(4))
            let infoPath = workDirectory.appendingPathComponent("Payload/\(appBundle)/Info.plist").path
            if let info = NSDictionary(contentsOfFile: infoPath) {
                bundleIdentifier = info["CFBundleIdentifier"] as? String ?? ""
            }
        }

        guard let enumerator = manager.enumerator(
            at: workDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true, (values?.fileSize ?? 0) > 4096 else { continue }
            guard let handle = try? FileHandle(forReadingFrom: file),
                  let head = try? handle.read(upToCount: 8) else { continue }
            try? handle.close()
            guard MachOScanner.looksLikeMachO(head) else { continue }
            binaries += 1
            if MachOScanner.scan(fileURL: file).isEncryptedOnModernArchitectures {
                encrypted += 1
            }
        }

        return DecryptScanResult(
            binaryCount: binaries,
            encryptedCount: encrypted,
            appName: appName,
            bundleIdentifier: bundleIdentifier
        )
    }

    static func analyze(ipaPath: String) async -> DecryptRecord {
        let fileManager = FileManager.default
        let ipaURL = URL(fileURLWithPath: ipaPath)
        var record = DecryptRecord(
            id: UUID(),
            name: ipaURL.lastPathComponent,
            appName: ipaURL.deletingPathExtension().lastPathComponent,
            bundleIdentifier: "",
            binaryCount: 0,
            encryptedCount: 0,
            status: .failed,
            message: nil,
            outputPath: nil,
            sourcePath: ipaPath,
            createdAt: Date()
        )

        guard fileManager.fileExists(atPath: ipaPath) else {
            record.message = "dc_err_missing".localized
            return record
        }

        record.status = .pending
        record.message = "dc_pending_hint".localized
        return record
    }

    static func decrypt(
        _ record: DecryptRecord,
        cancelToken: DecryptCancelToken? = nil,
        context: DecryptContext? = nil,
        onEvent: (@Sendable (DecryptEvent) -> Void)? = nil
    ) async -> DecryptRecord {
        var updated = record
        guard let path = record.sourcePath else {
            updated.status = .failed
            updated.message = "dc_err_missing".localized
            return updated
        }

        DiagnosticsLog.log("decrypt start \(URL(fileURLWithPath: path).lastPathComponent)")
        do {
            let outcome = try await Task.detached(priority: .userInitiated) {
                try FairPlayDecryptor.decrypt(
                    ipaURL: URL(fileURLWithPath: path),
                    cancelToken: cancelToken,
                    context: context,
                    onEvent: onEvent
                )
            }.value
            updated.status = .completed
            DiagnosticsLog.log("decrypt done \(outcome.outputURL.lastPathComponent) decrypted=\(outcome.decrypted) failed=\(outcome.failed)")
            updated.outputPath = outcome.outputURL.path
            updated.binaryCount = outcome.decrypted + outcome.plain + outcome.failed
            updated.encryptedCount = outcome.decrypted
            updated.message = outcome.decrypted == 0
                ? "dc_done_plain".localized
                : "dc_done_detail".localized(outcome.decrypted, outcome.failed)
        } catch {
            updated.status = .failed
            DiagnosticsLog.log("decrypt failed \(error.localizedDescription)")
            updated.message = error.localizedDescription
        }
        return updated
    }

    static func decryptBatch(
        _ records: [DecryptRecord],
        context: DecryptContext? = nil,
        onEvent: (@Sendable (DecryptEvent) -> Void)? = nil
    ) async -> [DecryptRecord] {
        var results: [DecryptRecord] = []
        for record in records {
            results.append(await decrypt(record, context: context, onEvent: onEvent))
        }
        return results
    }

    static func decryptFull(
        ipaPath: String,
        cancelToken: DecryptCancelToken? = nil,
        context: DecryptContext? = nil,
        onEvent: (@Sendable (DecryptEvent) -> Void)? = nil
    ) async -> DecryptRecord {
        let fileManager = FileManager.default
        let ipaURL = URL(fileURLWithPath: ipaPath)
        var record = DecryptRecord(
            id: UUID(),
            name: ipaURL.lastPathComponent,
            appName: ipaURL.deletingPathExtension().lastPathComponent,
            bundleIdentifier: "",
            binaryCount: 0,
            encryptedCount: 0,
            status: .failed,
            message: nil,
            outputPath: nil,
            sourcePath: ipaPath,
            createdAt: Date()
        )
        guard fileManager.fileExists(atPath: ipaPath) else {
            record.message = "dc_err_missing".localized
            return record
        }
        return await decrypt(record, cancelToken: cancelToken, context: context, onEvent: onEvent)
    }
}
