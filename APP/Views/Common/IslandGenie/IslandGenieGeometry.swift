import UIKit

enum IslandGenieCutoutKind {
    case island
    case notch
    case virtual
}

enum IslandGenieGeometry {
    private static let exclusionAreaKey = "_exclusionArea"

    static func kind(in window: UIWindow) -> IslandGenieCutoutKind {
        let screen = window.windowScene?.screen ?? UIScreen.main
        if let rect = systemCutoutRect(screen: screen) {
            return rect.minY > 0 ? .island : .notch
        }
        if isIslandModel() {
            return .island
        }
        if window.safeAreaInsets.top > 24 {
            return .notch
        }
        return .virtual
    }

    static func islandRect(in window: UIWindow) -> CGRect {
        let screen = window.windowScene?.screen ?? UIScreen.main
        if let rect = systemCutoutRect(screen: screen) {
            return window.convert(rect, from: screen.coordinateSpace)
        }
        let width = window.bounds.width
        switch kind(in: window) {
        case .island:
            return CGRect(x: (width - 125) / 2, y: 11, width: 125, height: 37)
        case .notch:
            return CGRect(x: (width - 210) / 2, y: 0, width: 210, height: 31)
        case .virtual:
            return CGRect(x: (width - 104) / 2, y: 8, width: 104, height: 30)
        }
    }

    static func hasPhysicalIsland(in window: UIWindow) -> Bool {
        kind(in: window) == .island
    }

    private static func systemCutoutRect(screen: UIScreen) -> CGRect? {
        guard screen.responds(to: NSSelectorFromString(exclusionAreaKey)),
              let area = screen.value(forKey: exclusionAreaKey) as? NSObject,
              area.responds(to: NSSelectorFromString("rect")),
              let rect = area.value(forKey: "rect") as? CGRect,
              !rect.isEmpty
        else {
            return nil
        }
        return rect
    }

    private static func isIslandModel() -> Bool {
        let identifier = modelIdentifier()
        guard identifier.hasPrefix("iPhone") else { return false }
        if identifier == "iPhone17,5" || identifier == "iPhone18,5" { return false }
        let value = identifier.dropFirst("iPhone".count).replacingOccurrences(of: ",", with: ".")
        guard let number = Double(value) else { return false }
        return number > 15.0
    }

    private static func modelIdentifier() -> String {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? ""
        #else
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
        #endif
    }
}
