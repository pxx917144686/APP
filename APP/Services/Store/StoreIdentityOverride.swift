import Foundation

enum StoreIdentityOverride {
    private static let serialKey = "store_serial_override"
    private static let guidKey = "store_guid_override"

    static var serialNumber: String? {
        get {
            let value = (UserDefaults.standard.string(forKey: serialKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        set {
            let value = (newValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                UserDefaults.standard.removeObject(forKey: serialKey)
            } else {
                UserDefaults.standard.set(value, forKey: serialKey)
            }
        }
    }

    static var guid: String? {
        get {
            let value = (UserDefaults.standard.string(forKey: guidKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ":", with: "")
                .replacingOccurrences(of: "-", with: "")
                .uppercased()
            guard value.count == 12,
                  value.allSatisfy({ $0.isHexDigit }) else { return nil }
            return value
        }
        set {
            let value = (newValue ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ":", with: "")
                .replacingOccurrences(of: "-", with: "")
                .uppercased()
            if value.isEmpty {
                UserDefaults.standard.removeObject(forKey: guidKey)
            } else {
                UserDefaults.standard.set(value, forKey: guidKey)
            }
        }
    }

    static var resolvedSerial: String? { DeviceSerial.resolve() }

    static var isActive: Bool { resolvedSerial != nil || deviceUDID != nil || guid != nil }

    static var effectiveSerialForRequest: String { resolvedSerial ?? "0" }

    static var deviceUDID: String? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.count),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let devices = plist["ProvisionedDevices"] as? [String],
              let first = devices.first else { return nil }
        return first
    }

    static var deviceModel: String {
        var system = utsname()
        uname(&system)
        return withUnsafePointer(to: &system.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 256) { cString in
                String(cString: cString)
            }
        }
    }
}
