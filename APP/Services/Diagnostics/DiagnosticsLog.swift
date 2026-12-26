import Foundation

enum DiagnosticsLog {
    private static let sizeLimit = 256_000
    private static let tailKeep = 128_000
    private static let queue = DispatchQueue(label: "app.diagnostics.log")

    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("diagnostics.log")
    }

    static func log(_ event: String) {
        let stamp = Self.formatter.string(from: Date())
        let line = "[\(stamp)] \(event)\n"
        queue.async {
            compactIfNeeded()
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    static func masked(_ value: String) -> String {
        guard value.count > 4 else { return "…" }
        return "…" + String(value.suffix(4))
    }

    static var text: String? {
        guard let value = try? String(contentsOf: fileURL, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    static func tail(_ maxLines: Int = 300) -> String? {
        guard let value = text else { return nil }
        let lines = value.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > maxLines else { return value }
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func compactIfNeeded() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? Int64, size > sizeLimit,
              let data = try? Data(contentsOf: fileURL) else { return }
        try? data.suffix(tailKeep).write(to: fileURL, options: .atomic)
    }
}

enum DeveloperOptions {
    private static let key = "developer_options_enabled"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
