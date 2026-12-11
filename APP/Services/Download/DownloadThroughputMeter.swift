import Foundation

final class DownloadThroughputMeter {
    private struct Sample {
        let bytes: Int64
        let start: Double
        let end: Double
    }

    private let lock = NSLock()
    private var samples: [Sample] = []
    private let window: Double
    private let maximumSamples: Int
    private let minimumBytes: Int64 = 256 * 1024
    private let minimumBusyTime: Double = 0.02

    init(window: Double = 15.0, maximumSamples: Int = 128) {
        self.window = window
        self.maximumSamples = maximumSamples
    }

    func add(bytes: Int64, start: Double, end: Double) {
        guard bytes > 0, end > start, start.isFinite, end.isFinite else { return }
        let sample = Sample(bytes: bytes, start: start, end: end)
        lock.lock()
        samples.append(sample)
        if samples.count > maximumSamples {
            samples.removeFirst(samples.count - maximumSamples)
        }
        lock.unlock()
    }

    func estimate(now: Double) -> Double? {
        lock.lock()
        let recent = samples.filter { $0.end >= now - window }.sorted { $0.start < $1.start }
        lock.unlock()

        guard !recent.isEmpty else { return nil }

        var bytes: Int64 = 0
        var busyTime: Double = 0
        var busyStart: Double?
        var busyEnd: Double = 0

        for sample in recent {
            bytes += sample.bytes
            if busyStart != nil && sample.start <= busyEnd {
                busyEnd = max(busyEnd, sample.end)
            } else {
                if let busyStart {
                    busyTime += busyEnd - busyStart
                }
                busyStart = sample.start
                busyEnd = sample.end
            }
        }
        if let busyStart {
            busyTime += busyEnd - busyStart
        }

        guard bytes >= minimumBytes, busyTime >= minimumBusyTime else { return nil }
        return Double(bytes) / busyTime
    }

    func reset() {
        lock.lock()
        samples.removeAll()
        lock.unlock()
    }
}
