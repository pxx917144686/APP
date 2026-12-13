import Foundation

enum SinfFormat: String {
    case legacy
    case genericCMS = "new-cms"
    case unknown
}

struct SinfScan {
    var legacy = 0
    var genericCMS = 0
    var unknown = 0

    var total: Int { legacy + genericCMS + unknown }
    var isGenericOnly: Bool { genericCMS > 0 && legacy == 0 }

    var summary: String {
        "legacy=\(legacy)  new-cms=\(genericCMS)  unknown=\(unknown)"
    }
}

enum SinfInspector {
    static func format(of data: Data) -> SinfFormat {
        guard data.count >= 8 else { return .unknown }
        let tag = data.subdata(in: 4..<8)
        if tag == Data("sinf".utf8) { return .legacy }
        if tag == Data("UUID".utf8) { return .genericCMS }
        return .unknown
    }

    static func scan(appDir: URL) -> SinfScan {
        var scan = SinfScan()
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: appDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return scan }

        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "sinf",
                  url.path.contains("/SC_Info/") else { continue }
            guard let data = try? Data(contentsOf: url) else { continue }
            switch format(of: data) {
            case .legacy: scan.legacy += 1
            case .genericCMS: scan.genericCMS += 1
            case .unknown: scan.unknown += 1
            }
        }
        return scan
    }

    static func scan(ipaURL: URL) -> SinfScan {
        var scan = SinfScan()
        guard let reader = ZipReader(url: ipaURL) else { return scan }
        for entry in reader.entries {
            let name = entry.filename
            guard name.hasSuffix(".sinf"), name.contains("/SC_Info/") else { continue }
            guard let data = reader.data(for: entry) else { continue }
            switch format(of: data) {
            case .legacy: scan.legacy += 1
            case .genericCMS: scan.genericCMS += 1
            case .unknown: scan.unknown += 1
            }
        }
        return scan
    }
}
