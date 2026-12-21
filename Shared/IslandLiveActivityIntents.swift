import ActivityKit
import AppIntents
import Foundation

enum IslandLiveActivityCommandBridge {
    static let suiteName = AppGroupResolver.identifier
    static let storageKey = "island.pendingCommands"
    static let darwinNotification = "com.pxx917144686.App.islandCommand"

    static func enqueue(action: String, key: String) {
        let defaults = UserDefaults(suiteName: suiteName)
        var commands = defaults?.array(forKey: storageKey) as? [[String: String]] ?? []
        commands.append([
            "action": action,
            "key": key,
            "at": "\(Date().timeIntervalSince1970)"
        ])
        defaults?.set(commands, forKey: storageKey)
        defaults?.synchronize()
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(darwinNotification as CFString),
            nil,
            nil,
            true
        )
    }
}

@available(iOS 17.0, *)
struct IslandLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Island Action"
    static var description = IntentDescription("Controls an island task.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Action")
    var action: String

    @Parameter(title: "Key")
    var key: String

    init() {}

    init(action: String, key: String) {
        self.action = action
        self.key = key
    }

    func perform() async throws -> some IntentResult {
        IslandLiveActivityCommandBridge.enqueue(action: action, key: key)
        return .result()
    }
}
