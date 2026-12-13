import Foundation

private func crashLogHandleException(_ exception: NSException) {
    let text = """
    [NSException] \(exception.name.rawValue)
    reason: \(exception.reason ?? "-")
    \(exception.callStackSymbols.joined(separator: "\n"))
    """
    CrashLogger.write(text)
}

enum CrashLogger {
    static let sizeLimit = 512_000
    static let tailKeep = 256_000

    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("last_crash.log")
    }

    static func install() {
        CGInstall(fileURL.path)
        NSSetUncaughtExceptionHandler(crashLogHandleException)
    }

    static func write(_ text: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let body = "\n=== \(stamp) ===\n\(text)\n"
        compactIfNeeded()
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(Data(body.utf8))
            try? handle.close()
        } else {
            try? body.write(to: fileURL, atomically: true, encoding: .utf8)
        }
    }

    static var lastCrash: String? {
        try? String(contentsOf: fileURL, encoding: .utf8)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static func compactIfNeeded() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? Int64, size > sizeLimit,
              let data = try? Data(contentsOf: fileURL) else { return }
        try? data.suffix(tailKeep).write(to: fileURL, options: .atomic)
    }
}
