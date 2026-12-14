import Foundation

actor SpeedCurveStore {
    static let shared = SpeedCurveStore()

    private struct Stored: Codable {
        var time: [Double]
        var bytes: [Int64]
        var speed: [Double]
        var elapsed: [Double]?
    }

    private nonisolated var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("TransferCurves", isDirectory: true)
    }

    private nonisolated func fileURL(_ id: String) -> URL {
        directory.appendingPathComponent(id + ".json")
    }

    func save(id: String, samples: [DownloadRuntime.SpeedSample]) {
        guard !samples.isEmpty else { return }
        let stored = Stored(
            time: samples.map { $0.time },
            bytes: samples.map { $0.bytes },
            speed: samples.map { $0.speed },
            elapsed: samples.map { $0.elapsed ?? 0 }
        )
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(stored)
            try data.write(to: fileURL(id), options: .atomic)
        } catch {
        }
    }

    nonisolated func load(id: String) -> [DownloadRuntime.SpeedSample] {
        guard let data = try? Data(contentsOf: fileURL(id)),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.time.count == stored.bytes.count,
              stored.time.count == stored.speed.count else { return [] }
        return (0..<stored.time.count).map { index in
            DownloadRuntime.SpeedSample(
                time: stored.time[index],
                bytes: stored.bytes[index],
                speed: stored.speed[index],
                elapsed: stored.elapsed.flatMap { $0.count == stored.time.count ? $0[index] : nil }
            )
        }
    }
}
