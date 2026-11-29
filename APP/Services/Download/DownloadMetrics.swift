import Foundation

struct DownloadMetrics: Equatable {
    var completedBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var instantSpeed: Double = 0
    var averageSpeed: Double = 0
    var peakSpeed: Double = 0
    var elapsed: TimeInterval = 0
    var remainingTime: TimeInterval = 0

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(completedBytes) / Double(totalBytes)))
    }

    var remainingBytes: Int64 {
        max(0, totalBytes - completedBytes)
    }

    var trend: Int {
        guard instantSpeed > 0, averageSpeed > 0 else { return 0 }
        if instantSpeed > averageSpeed * 1.03 { return 1 }
        if instantSpeed < averageSpeed * 0.97 { return -1 }
        return 0
    }
}

enum TransferFormat {
    static func speed(_ value: Double) -> String {
        let speed = value.isFinite ? max(0, value) : 0
        if speed >= 1_048_576 {
            return String(format: "%.1f MB/s", speed / 1_048_576)
        }
        if speed >= 1024 {
            return String(format: "%.0f KB/s", speed / 1024)
        }
        return String(format: "%.0f B/s", speed)
    }

    static func speedCompact(_ value: Double) -> String {
        let speed = value.isFinite ? max(0, value) : 0
        if speed >= 1_048_576 {
            return String(format: "%.1fM", speed / 1_048_576)
        }
        if speed >= 1024 {
            return String(format: "%.0fK", speed / 1024)
        }
        return String(format: "%.0fB", speed)
    }

    static func bytes(_ value: Int64) -> String {
        let bytes = Double(max(0, value))
        if bytes >= 1_073_741_824 {
            return String(format: "%.2f GB", bytes / 1_073_741_824)
        }
        if bytes >= 1_048_576 {
            return String(format: "%.1f MB", bytes / 1_048_576)
        }
        if bytes >= 1024 {
            return String(format: "%.0f KB", bytes / 1024)
        }
        return String(format: "%.0f B", bytes)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "--:--" }
        return clock(seconds)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int((seconds.isFinite ? max(0, seconds) : 0).rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remainder = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%02d:%02d", minutes, remainder)
    }
}
