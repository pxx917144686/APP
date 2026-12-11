import SwiftUI
import ActivityKit
import Foundation
import os
import WidgetKit

struct IslandAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String
        var phase: String
        var detail: String
        var progress: Double
        var remaining: String
        var status: String
        var staleDate: Date?
        var curve: IslandCurveSnapshot? = nil
        /// Self-animating progress bar window (system ProgressView(timerInterval:)).
        var progressBarStart: Date? = nil
        var progressBarEnd: Date? = nil
        /// App Group 内 `island-icons/` 下的图标文件名，供小组件渲染对应应用图标。
        var iconFile: String? = nil

        var isFinished: Bool {
            status != "running"
        }
    }

    var kind: String
    var startedAt: Date
    var taskKey: String
}

struct IslandCurvePoint: Codable, Hashable {
    var x: Double
    var speed: Double
}

struct IslandCurveSnapshot: Codable, Hashable {
    var points: [IslandCurvePoint]
    var avgSpeed: Double
    var peakSpeed: Double
    var hud: String
}

struct DecryptActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String
        var step: String
        var detail: String
        var status: String
        var entryCount: Int

        var isFinished: Bool {
            status != "running"
        }
    }

    var startedAt: Date
    var taskKey: String
}

struct InstallActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String
        var step: String
        var detail: String
        var status: String

        var isFinished: Bool {
            status != "running"
        }
    }

    var startedAt: Date
    var taskKey: String
}

func islandDurationString(_ seconds: Int32, position: Int32? = nil) -> String {
    var duration = seconds
    if let position {
        duration = max(0, duration - position)
    }
    let hours = duration / 3600
    let minutes = duration / 60 % 60
    let remaining = duration % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, remaining)
    }
    return String(format: "%d:%02d", minutes, remaining)
}

enum IslandTaskKind {
    static let download = "download"
    static let sign = "sign"
    static let decrypt = "decrypt"
    static let install = "install"
    static let app = "app"
}

enum IslandTaskKey {
    static func download(_ id: UUID) -> String { "download-\(id.uuidString)" }
    static func sign(_ id: UUID) -> String { "sign-\(id.uuidString)" }
    static func decrypt(_ id: UUID) -> String { "decrypt-\(id.uuidString)" }
    static func install(_ id: UUID) -> String { "install-\(id.uuidString)" }
    static let app = "app-presence"

    static func id(from key: String, prefix: String) -> UUID? {
        guard key.hasPrefix(prefix + "-") else { return nil }
        return UUID(uuidString: String(key.dropFirst(prefix.count + 1)))
    }
}

enum IslandRelevance {
    static func score(status: String, kind: String) -> Double {
        switch status {
        case "running":
            return kind == IslandTaskKind.app ? 100 : 90
        case "paused":
            return 50
        case "done":
            return 20
        default:
            return 10
        }
    }
}

@available(iOS 16.2, *)
func islandAlert(title: String, body: String) -> AlertConfiguration {
    AlertConfiguration(
        title: LocalizedStringResource(stringLiteral: title),
        body: LocalizedStringResource(stringLiteral: body),
        sound: .default
    )
}

struct TaskSnapshotItem: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var kind: String
    var phase: String
    var progress: Double
    var status: String
    var updatedAt: Date

    var isRunning: Bool {
        status == "running"
    }
}

enum TaskSnapshotStore {
    static let appGroup = "group.b26d9af3ffccda33.1"
    private static let fileName = "task-snapshot.json"
    private static let limit = 20

    static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName)
    }

    static func load() -> [TaskSnapshotItem] {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode([TaskSnapshotItem].self, from: data)) ?? []
    }

    static func upsert(
        key: String,
        title: String,
        kind: String,
        phase: String,
        progress: Double,
        status: String
    ) {
        var items = load()
        let item = TaskSnapshotItem(
            id: key,
            title: title,
            kind: kind,
            phase: phase,
            progress: min(max(progress, 0), 1),
            status: status,
            updatedAt: Date()
        )
        if let index = items.firstIndex(where: { $0.id == key }) {
            items[index] = item
        } else {
            items.insert(item, at: 0)
        }
        items.sort { $0.updatedAt > $1.updatedAt }
        if items.count > limit {
            items = Array(items.prefix(limit))
        }
        save(items)
    }

    static func remove(key: String) {
        var items = load()
        items.removeAll { $0.id == key }
        save(items)
    }

    private static func save(_ items: [TaskSnapshotItem]) {
        guard let url = fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: url, options: .atomic)
        reloadIfNeeded()
    }

    private static let reloadLock = NSLock()
    private static var lastReload = Date.distantPast

    private static func reloadIfNeeded() {
        reloadLock.lock()
        let now = Date()
        let shouldReload = now.timeIntervalSince(lastReload) > 5
        if shouldReload { lastReload = now }
        reloadLock.unlock()
        guard shouldReload else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// 把下载任务的应用图标缩成小 PNG 写入 App Group，灵动岛/锁屏小组件据此
/// 渲染“对应应用的图标”，而不是主 App 的通用徽章。
enum IslandIconStore {
    static let appGroup = "group.b26d9af3ffccda33.1"
    private static let directoryName = "island-icons"
    private static let maxPixel: CGFloat = 120
    private static let sweepInterval: TimeInterval = 24 * 3600
    private static let sweepRetention: TimeInterval = 14 * 24 * 3600

    private struct InflightState {
        var paths: Set<String> = []
        var lastSweepAt = Date.distantPast
    }

    private static let inflightState = OSAllocatedUnfairLock(initialState: InflightState())

    static func fileName(forKey key: String) -> String {
        "\(sanitized(key)).png"
    }

    static func fileURL(forKey key: String) -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent(fileName(forKey: key))
    }

    static func hasIcon(forKey key: String) -> Bool {
        guard let url = fileURL(forKey: key) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func remove(forKey key: String) {
        guard let url = fileURL(forKey: key) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// 幂等：图标已存在则直接返回；下载/缩放/写入全部在后台线程。
    static func prepare(forKey key: String, iconURLString: String?) {
        guard let iconURLString, !iconURLString.isEmpty,
              let fileURL = fileURL(forKey: key) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: fileURL.path) { return }
        sweepIfNeeded()
        let path = fileURL.path
        let isNew = inflightState.withLock { $0.paths.insert(path).inserted }
        guard isNew else { return }

        let url = URL(string: iconURLString)
        Task.detached(priority: .utility) {
            defer {
                _ = inflightState.withLock { $0.paths.remove(path) }
            }
            guard let url else { return }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let image = AppImageDownsampler.downsampledImage(from: data, maxPixel: maxPixel),
                  let png = image.pngData(), !png.isEmpty else { return }
            try? png.write(to: URL(fileURLWithPath: path), options: .atomic)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// 任务键按 UUID 生成，图标文件会累积；每天顺手清一次过期文件。
    private static func sweepIfNeeded() {
        let shouldSweep = inflightState.withLock { state -> Bool in
            let should = Date().timeIntervalSince(state.lastSweepAt) > sweepInterval
            if should { state.lastSweepAt = Date() }
            return should
        }
        guard shouldSweep,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
                .appendingPathComponent(directoryName, isDirectory: true) else { return }
        let fm = FileManager.default
        let contents = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-sweepRetention)
        for file in contents {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            if modified < cutoff {
                try? fm.removeItem(at: file)
            }
        }
    }

    private static func sanitized(_ key: String) -> String {
        String(key.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
    }
}

struct IslandProgressBar: View {
    let progress: Double
    let tint: Color
    var height: CGFloat = 8
    var track: Color = Color.primary.opacity(0.08)

    private var fraction: CGFloat {
        CGFloat(min(max(progress, 0), 1))
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(track)

            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.75), tint],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .overlay(alignment: .top) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.20))
                        .frame(height: 2)
                        .padding(.horizontal, 2)
                        .padding(.top, 1)
                }
                .scaleEffect(x: max(0.0001, fraction), anchor: .leading)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .animation(.linear(duration: 0.25), value: progress)
        .accessibilityHidden(true)
    }
}
