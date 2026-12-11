import Foundation

struct IPADetails {
    enum ComponentKind: String {
        case main
        case appex
        case framework
        case watch
        case bundle

        var icon: String {
            switch self {
            case .main: return "shippingbox.fill"
            case .appex: return "puzzlepiece.extension.fill"
            case .framework: return "square.stack.3d.up.fill"
            case .watch: return "applewatch"
            case .bundle: return "folder.fill"
            }
        }

        var title: String {
            switch self {
            case .main: return "detail_kind_main".localized
            case .appex: return "detail_kind_appex".localized
            case .framework: return "detail_kind_framework".localized
            case .watch: return "detail_kind_watch".localized
            case .bundle: return "detail_kind_bundle".localized
            }
        }
    }

    struct Component: Identifiable {
        static let mainBundle = "Main Bundle"

        var id: String { path }

        let path: String
        let kind: ComponentKind
        let size: Int64
        var isEncrypted: Bool
    }

    struct Entitlement: Identifiable {
        var id: String { key }

        let key: String
        let value: String
        let isHighlighted: Bool
    }

    struct ProvisioningProfile {
        let name: String?
        let teamIdentifier: String?
        let expiry: Date?
        let deviceCount: Int
        let entitlements: [Entitlement]

        static func parse(_ data: Data) -> ProvisioningProfile? {
            guard let start = data.range(of: Data("<?xml".utf8)),
                  let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else {
                return nil
            }
            let plistData = Data(data[start.lowerBound..<end.upperBound])
            guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil),
                  let dict = plist as? [String: Any] else { return nil }

            var items: [Entitlement] = []
            if let ents = dict["Entitlements"] as? [String: Any] {
                for key in ents.keys.sorted() {
                    items.append(Entitlement(
                        key: key,
                        value: describe(ents[key]),
                        isHighlighted: highlightedEntitlement(key)
                    ))
                }
            }

            return ProvisioningProfile(
                name: dict["Name"] as? String,
                teamIdentifier: (dict["TeamIdentifier"] as? [String])?.first,
                expiry: dict["ExpirationDate"] as? Date,
                deviceCount: (dict["ProvisionedDevices"] as? [String])?.count ?? 0,
                entitlements: items
            )
        }

        private static func highlightedEntitlement(_ key: String) -> Bool {
            key.contains("application-groups")
                || key.contains("get-task-allow")
                || key.contains("team-identifier")
                || key.contains("application-identifier")
                || key.contains("aps-environment")
        }

        private static func describe(_ value: Any?) -> String {
            guard let value else { return "—" }
            if let string = value as? String { return string }
            if let number = value as? NSNumber { return number.stringValue }
            if let array = value as? [Any] {
                return array.map { describe($0) }.joined(separator: ", ")
            }
            if let dict = value as? [String: Any] {
                if JSONSerialization.isValidJSONObject(dict),
                   let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
                   let text = String(data: data, encoding: .utf8) {
                    return text
                }
                return dict.description
            }
            return String(describing: value)
        }
    }

    static let iconByteLimit = 8 * 1024 * 1024

    var appPath = ""
    var executablePath: String?

    var name = ""
    var bundleIdentifier = ""
    var version = ""
    var buildNumber = ""
    var minimumOS = ""
    var deviceFamilies: [String] = []
    var architectures: [String] = []

    var binaryCount = 0
    var encryptedCount = 0
    var totalSize: Int64 = 0
    var fileCount = 0
    var ipaSize: Int64 = 0
    var scannedFiles = 0
    var scanTotal = 0

    var teamIdentifier: String?
    var profileName: String?
    var profileExpiry: Date?
    var provisionedDevices = 0

    var entitlements: [Entitlement] = []
    var linkedLibraries: [String] = []
    var components: [Component] = []

    var iconPNG: Data?
    var hasSCInfo = false

    var isEncrypted: Bool { encryptedCount > 0 }
    var isScanning: Bool { scannedFiles < scanTotal }

    static func componentKey(for relative: String) -> String? {
        let parts = relative.split(separator: "/").map(String.init)
        guard let first = parts.first else { return nil }

        if first == "PlugIns", parts.count > 1 { return "PlugIns/\(parts[1])" }
        if first == "Extensions", parts.count > 1 { return "Extensions/\(parts[1])" }
        if first == "Frameworks", parts.count > 1 { return "Frameworks/\(parts[1])" }
        if first == "Watch" { return "Watch" }
        if first == "SC_Info" { return nil }
        if first.hasSuffix(".app") || first.hasSuffix(".appex") { return first }
        return Component.mainBundle
    }

    static func componentKind(for path: String) -> ComponentKind {
        if path.hasPrefix("Watch") { return .watch }
        if path.hasSuffix(".appex") { return .appex }
        if path.hasSuffix(".framework") { return .framework }
        if path.hasSuffix(".bundle") { return .bundle }
        if path.hasPrefix("PlugIns") || path.hasPrefix("Extensions") { return .appex }
        if path.hasPrefix("Frameworks") { return .framework }
        return .main
    }

    static func familyName(_ id: Int) -> String {
        switch id {
        case 1: return "iPhone"
        case 2: return "iPad"
        case 3: return "Apple TV"
        case 4: return "Apple Watch"
        case 6: return "Mac"
        case 7: return "Vision"
        default: return "Family \(id)"
        }
    }
}

enum IPAInspector {
    enum InspectionError: Error {
        case noPayload
    }

    private static let cache = LRUCache<String, IPADetails>(capacity: 12)
    private static let fatReadLimit = 64 * 1024 * 1024
    private static let headerBytes = 32

    static func inspect(url: URL, onReport: @escaping @Sendable (IPADetails) async -> Void) async throws {
        let key = cacheKey(for: url)
        if let key, let cached = cache.get(key), !cached.isScanning {
            await onReport(cached)
            return
        }

        guard let reader = ZipReader(url: url) else {
            var report = try IPAAnalyzer.analyze(ipaURL: url)
            report.ipaSize = fileSize(of: url)
            if let key { cache.put(report, forKey: key) }
            await onReport(report)
            return
        }

        var report: IPADetails
        if let key, let cached = cache.get(key) {
            report = cached
        } else {
            report = try quick(reader: reader)
            report.ipaSize = fileSize(of: url)
            if let key { cache.put(report, forKey: key) }
        }
        await onReport(report)

        report = try await deepen(report, reader: reader, onProgress: onReport)
        try Task.checkCancellation()
        if let key { cache.put(report, forKey: key) }
        await onReport(report)
    }

    static func brief(url: URL) throws -> IPADetails {
        guard let reader = ZipReader(url: url) else {
            var report = try IPAAnalyzer.analyze(ipaURL: url)
            report.ipaSize = fileSize(of: url)
            return report
        }
        var details = try quick(reader: reader)
        details.ipaSize = fileSize(of: url)
        guard let executable = details.executablePath,
              let header = reader.prefix(named: executable, maxBytes: headerBytes),
              MachOPrefix.looksLikeMachO(header) else {
            details.scannedFiles = details.scanTotal
            return details
        }
        var bytes = reader.prefix(named: executable, maxBytes: MachOPrefix.headerLength(in: header)) ?? header
        var summary = MachOPrefix.read(bytes)
        if summary.hasUnreadSlices,
           (reader.entry(named: executable)?.uncompressedSize ?? 0) <= fatReadLimit,
           let whole = reader.data(named: executable) {
            bytes = whole
            summary = MachOPrefix.read(bytes)
        }
        details.architectures = summary.architectures
        if details.minimumOS.isEmpty {
            details.minimumOS = summary.minimumOS ?? ""
        }
        details.binaryCount = 1
        details.encryptedCount = summary.isEncryptedOnModernArchitectures ? 1 : 0
        details.scannedFiles = details.scanTotal
        return details
    }

    static func quick(reader: ZipReader) throws -> IPADetails {
        guard let infoEntry = reader.entries.first(where: { isAppInfo($0.filename) }),
              let infoData = reader.data(for: infoEntry),
              let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any] else {
            throw InspectionError.noPayload
        }

        var details = IPADetails()
        details.appPath = String(infoEntry.filename.dropLast("Info.plist".count))
        if let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty {
            details.executablePath = details.appPath + executable
        }

        let bundleDirectory = details.appPath.split(separator: "/").last.map(String.init) ?? ""
        details.name = [info["CFBundleDisplayName"] as? String, info["CFBundleName"] as? String]
            .compactMap { $0 }
            .first { !$0.isEmpty }
            ?? (bundleDirectory as NSString).deletingPathExtension
        details.bundleIdentifier = info["CFBundleIdentifier"] as? String ?? ""
        details.version = info["CFBundleShortVersionString"] as? String ?? ""
        details.buildNumber = info["CFBundleVersion"] as? String ?? ""
        details.minimumOS = info["MinimumOSVersion"] as? String ?? ""
        if let families = info["UIDeviceFamily"] as? [Int] {
            details.deviceFamilies = families.map(IPADetails.familyName)
        }

        details.iconPNG = icon(reader: reader, appPath: details.appPath, info: info)

        if let data = reader.data(named: details.appPath + "embedded.mobileprovision"),
           let profile = IPADetails.ProvisioningProfile.parse(data) {
            details.teamIdentifier = profile.teamIdentifier
            details.profileName = profile.name
            details.profileExpiry = profile.expiry
            details.provisionedDevices = profile.deviceCount
            details.entitlements = profile.entitlements
        }

        let scInfo = details.appPath + "SC_Info/"
        details.hasSCInfo = reader.entries.contains { $0.filename.hasPrefix(scInfo) }

        var sizes: [String: Int64] = [:]
        for entry in reader.entries where !entry.isDirectory && entry.filename.hasPrefix(details.appPath) {
            details.fileCount += 1
            details.totalSize += Int64(entry.uncompressedSize)
            let relative = String(entry.filename.dropFirst(details.appPath.count))
            if let key = IPADetails.componentKey(for: relative) {
                sizes[key, default: 0] += Int64(entry.uncompressedSize)
            }
        }
        details.components = sizes.sorted { $0.value > $1.value }.map {
            IPADetails.Component(path: $0.key, kind: IPADetails.componentKind(for: $0.key), size: $0.value, isEncrypted: false)
        }
        details.scanTotal = candidates(in: reader, appPath: details.appPath).count
        return details
    }

    private static func candidates(in reader: ZipReader, appPath: String) -> [ZipEntry] {
        reader.entries.filter {
            !$0.isDirectory && $0.filename.hasPrefix(appPath) && $0.uncompressedSize >= headerBytes
        }
    }

    private static func deepen(
        _ base: IPADetails,
        reader: ZipReader,
        onProgress: @escaping @Sendable (IPADetails) async -> Void
    ) async throws -> IPADetails {
        var details = base
        var files = candidates(in: reader, appPath: details.appPath)
        if let executable = details.executablePath,
           let index = files.firstIndex(where: { $0.filename == executable }) {
            files.insert(files.remove(at: index), at: 0)
        }

        details.scannedFiles = 0
        details.scanTotal = files.count
        let reportStride = max(1, files.count / 12)

        for (index, entry) in files.enumerated() {
            if index % 16 == 0 { try Task.checkCancellation() }
            details.scannedFiles = index + 1

            guard let header = reader.prefix(named: entry.filename, maxBytes: headerBytes),
                  MachOPrefix.looksLikeMachO(header) else { continue }
            var bytes = reader.prefix(named: entry.filename, maxBytes: MachOPrefix.headerLength(in: header)) ?? header
            var summary = MachOPrefix.read(bytes)
            if summary.hasUnreadSlices, entry.uncompressedSize <= fatReadLimit,
               let whole = reader.data(named: entry.filename) {
                bytes = whole
                summary = MachOPrefix.read(bytes)
            }
            details.binaryCount += 1

            let relative = String(entry.filename.dropFirst(details.appPath.count))
            if summary.isEncryptedOnModernArchitectures {
                details.encryptedCount += 1
                if let key = IPADetails.componentKey(for: relative),
                   let position = details.components.firstIndex(where: { $0.path == key }) {
                    details.components[position].isEncrypted = true
                }
            }
            if entry.filename == details.executablePath {
                details.architectures = summary.architectures
                details.linkedLibraries = summary.libraries
                if details.minimumOS.isEmpty {
                    details.minimumOS = summary.minimumOS ?? ""
                }
            }
            if (index + 1) % reportStride == 0 {
                await onProgress(details)
            }
        }

        details.scannedFiles = details.scanTotal
        return details
    }

    private static func icon(reader: ZipReader, appPath: String, info: [String: Any]) -> Data? {
        var names: [String] = []
        if let file = info["CFBundleIconFile"] as? String { names.append(file) }
        names += info["CFBundleIconFiles"] as? [String] ?? []
        for key in ["CFBundleIcons~ipad", "CFBundleIcons"] {
            if let primary = (info[key] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any] {
                names += primary["CFBundleIconFiles"] as? [String] ?? []
                if let asset = primary["CFBundleIconName"] as? String { names.append(asset) }
            }
        }

        let suffixes = ["@3x.png", "@3x~iphone.png", "@2x~ipad.png", "@2x.png", "@2x~iphone.png", "~ipad.png", "~iphone.png", ".png"]
        var best: ZipEntry?
        for name in names {
            let base = name.lowercased().hasSuffix(".png") ? String(name.dropLast(4)) : name
            for suffix in suffixes {
                guard let entry = reader.entry(named: appPath + base + suffix), !entry.isDirectory,
                      entry.uncompressedSize > 0, entry.uncompressedSize <= IPADetails.iconByteLimit else { continue }
                if best.map({ entry.uncompressedSize > $0.uncompressedSize }) ?? true {
                    best = entry
                }
                break
            }
        }
        return best.flatMap { reader.data(for: $0) }
    }

    private static func isAppInfo(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        return parts.count == 3 && parts[0] == "Payload" && parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
    }

    private static func fileSize(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }

    private static func cacheKey(for url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize else { return nil }
        return "\(url.path)|\(size)|\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)"
    }
}
