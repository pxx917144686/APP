import Foundation

enum AppGroupResolver {
    static let identifier: String = resolve()

    static func candidateGroups() -> [String] {
        var groups: [String] = []
        if let configured = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String,
           !configured.isEmpty {
            groups.append(configured)
        }
        let live = liveEntitlementGroups()
        groups.append(contentsOf: live)
        if live.isEmpty {
            groups.append(contentsOf: profileGroups())
        }
        var seen = Set<String>()
        return groups.filter { seen.insert($0).inserted }
    }

    private static func resolve() -> String {
        let groups = candidateGroups()
        let manager = FileManager.default
        if let usable = groups.first(where: {
            manager.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }) {
            return usable
        }
        return groups.first ?? ""
    }

    private static func liveEntitlementGroups() -> [String] {
        typealias CreateFn = @convention(c) (CFAllocator?) -> CFTypeRef?
        typealias CopyFn = @convention(c) (CFTypeRef?, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> CFTypeRef?
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY) else { return [] }
        defer { dlclose(handle) }
        guard let createPtr = dlsym(handle, "SecTaskCreateFromSelf"),
              let copyPtr = dlsym(handle, "SecTaskCopyValueForEntitlement") else { return [] }
        let create = unsafeBitCast(createPtr, to: CreateFn.self)
        let copy = unsafeBitCast(copyPtr, to: CopyFn.self)
        guard let task = create(nil),
              let value = copy(task, "com.apple.security.application-groups" as CFString, nil) else { return [] }
        return (value as? [String]) ?? []
    }

    private static func profileGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url),
              let start = raw.range(of: Data("<?xml".utf8)),
              let end = raw.range(of: Data("</plist>".utf8), options: .backwards),
              start.lowerBound < end.upperBound,
              let plist = try? PropertyListSerialization.propertyList(
                from: raw.subdata(in: start.lowerBound..<end.upperBound), format: nil),
              let dictionary = plist as? [String: Any],
              let entitlements = dictionary["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return [] }
        return groups
    }
}
