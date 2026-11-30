import Foundation
import MetricKit

struct MetricDiagnosticRecord: Codable, Identifiable {
    let id: String
    let timestamp: Double
    let kind: String
    let durationMs: Double?
    let cpuMs: Double?
    let sampledMs: Double?
    let frames: [String]
}

final class MetricKitMonitor: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = MetricKitMonitor()

    private static let maxRecords = 200
    private let queue = DispatchQueue(label: "app.metrickit.storage", qos: .utility)

    private static var fileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "APP", isDirectory: true)
            .appendingPathComponent("diagnostics", isDirectory: true)
            .appendingPathComponent("metrickit.json")
    }

    func install() {
        MXMetricManager.shared.add(self)
    }

    nonisolated func metricManager(_ metricManager: MXMetricManager, didReceive metricPayloads: [MXMetricPayload]) {
    }

    nonisolated func metricManager(_ metricManager: MXMetricManager, didReceive diagnosticPayloads: [MXDiagnosticPayload]) {
        var records: [MetricDiagnosticRecord] = []

        for payload in diagnosticPayloads {
            let timestamp = payload.timeStampBegin.timeIntervalSince1970

            for hang in payload.hangDiagnostics ?? [] {
                records.append(MetricDiagnosticRecord(
                    id: UUID().uuidString,
                    timestamp: timestamp,
                    kind: "hang",
                    durationMs: hang.hangDuration.converted(to: .milliseconds).value,
                    cpuMs: nil,
                    sampledMs: nil,
                    frames: Self.frames(from: hang.callStackTree)
                ))
            }

            for exception in payload.cpuExceptionDiagnostics ?? [] {
                records.append(MetricDiagnosticRecord(
                    id: UUID().uuidString,
                    timestamp: timestamp,
                    kind: "cpu",
                    durationMs: nil,
                    cpuMs: exception.totalCPUTime.converted(to: .milliseconds).value,
                    sampledMs: exception.totalSampledTime.converted(to: .milliseconds).value,
                    frames: Self.frames(from: exception.callStackTree)
                ))
            }

            for exception in payload.diskWriteExceptionDiagnostics ?? [] {
                records.append(MetricDiagnosticRecord(
                    id: UUID().uuidString,
                    timestamp: timestamp,
                    kind: "disk",
                    durationMs: nil,
                    cpuMs: nil,
                    sampledMs: nil,
                    frames: Self.frames(from: exception.callStackTree)
                ))
            }
        }

        guard !records.isEmpty else { return }
        Self.shared.store(records)
    }

    private static func frames(from tree: MXCallStackTree) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: tree.jsonRepresentation()),
              let json = object as? [String: Any],
              let stacks = json["callStacks"] as? [[String: Any]],
              let first = stacks.first,
              let rootFrames = first["callStack"] as? [[String: Any]] else {
            return []
        }

        var result: [String] = []

        func visit(_ frame: [String: Any]) {
            guard result.count < 8 else { return }
            let binary = frame["binaryName"] as? String ?? "?"
            if let offset = frame["offsetIntoBinaryTextSegment"] as? NSNumber {
                result.append(String(format: "%@ + 0x%llX", binary, offset.uint64Value))
            } else {
                result.append(binary)
            }
            if let subFrames = frame["subFrames"] as? [[String: Any]] {
                subFrames.forEach { visit($0) }
            }
        }

        rootFrames.forEach { visit($0) }
        return result
    }

    private func store(_ newRecords: [MetricDiagnosticRecord]) {
        queue.sync {
            var all = Self.loadRecords() + newRecords
            if all.count > Self.maxRecords {
                all = Array(all.prefix(Self.maxRecords))
            }
            guard let data = try? JSONEncoder().encode(all) else { return }

            let fm = FileManager.default
            let directory = Self.fileURL.deletingLastPathComponent()
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? data.write(to: Self.fileURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.fileURL.path)
        }
    }

    static func loadRecords() -> [MetricDiagnosticRecord] {
        guard let data = try? Data(contentsOf: fileURL),
              let records = try? JSONDecoder().decode([MetricDiagnosticRecord].self, from: data) else {
            return []
        }
        return records.sorted { $0.timestamp > $1.timestamp }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func reportText() -> String {
        let records = loadRecords()
        guard !records.isEmpty else { return "No MetricKit diagnostics collected yet." }

        let formatter = ISO8601DateFormatter()
        var lines: [String] = []

        for record in records {
            let date = Date(timeIntervalSince1970: record.timestamp)
            lines.append("[\(formatter.string(from: date))] \(record.kind.uppercased())")
            if let value = record.durationMs {
                lines.append(String(format: "  duration: %.1f ms", value))
            }
            if let value = record.cpuMs {
                lines.append(String(format: "  cpu time: %.1f ms", value))
            }
            if let value = record.sampledMs {
                lines.append(String(format: "  sampled time: %.1f ms", value))
            }
            for frame in record.frames {
                lines.append("  - \(frame)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    static func exportFileURL() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("APP-MetricKit-Diagnostics.txt")
        try? reportText().write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
