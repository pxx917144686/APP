import Foundation

private func islandIntentDarwinCallback(
    _ center: CFNotificationCenter?,
    _ observer: UnsafeMutableRawPointer?,
    _ name: CFNotificationName?,
    _ object: UnsafeRawPointer?,
    _ userInfo: CFDictionary?
) {
    Task { @MainActor in
        IslandLiveActivityIntentBridge.processPending()
    }
}

@MainActor
enum IslandLiveActivityIntentBridge {
    static func install() {
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            nil,
            islandIntentDarwinCallback,
            IslandLiveActivityCommandBridge.darwinNotification as CFString,
            nil,
            .deliverImmediately
        )
        processPending()
    }

    static func processPending() {
        let defaults = UserDefaults(suiteName: IslandLiveActivityCommandBridge.suiteName)
        guard let commands = defaults?.array(forKey: IslandLiveActivityCommandBridge.storageKey) as? [[String: String]],
              !commands.isEmpty else { return }
        defaults?.removeObject(forKey: IslandLiveActivityCommandBridge.storageKey)
        defaults?.synchronize()

        for command in commands {
            guard let action = command["action"],
                  let key = command["key"],
                  let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "appisland://\(action)?key=\(encoded)") else { continue }
            IslandDeepLink.handle(url)
        }
    }
}
