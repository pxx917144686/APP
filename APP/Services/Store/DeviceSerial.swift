import Foundation

enum DeviceSerial {
    private static let autoKey = "device_serial_auto"

    static func resolve() -> String? {
        if let manual = StoreIdentityOverride.serialNumber { return manual }
        if let cached = UserDefaults.standard.string(forKey: autoKey),
           !cached.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return cached
        }
        if let detected = autoDetect() {
            UserDefaults.standard.set(detected, forKey: autoKey)
            DiagnosticsLog.log("serial auto-detected: \(DiagnosticsLog.masked(detected))")
            return detected
        }
        if let embedded = Bundle.main.object(forInfoDictionaryKey: "DeviceSerialFallback") as? String,
           !embedded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let value = embedded.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(value, forKey: autoKey)
            DiagnosticsLog.log("serial from embedded fallback: \(DiagnosticsLog.masked(value))")
            return value
        }
        DiagnosticsLog.log("serial auto-detect failed (no MobileGestalt/sysctl)")
        return nil
    }

    @discardableResult
    static func refresh() -> String? {
        UserDefaults.standard.removeObject(forKey: autoKey)
        return resolve()
    }

    static func autoDetect() -> String? {
        if let value = mobileGestaltSerial(), !value.isEmpty { return value }
        if let value = sysctlSerial(), !value.isEmpty { return value }
        return nil
    }

    private static func mobileGestaltSerial() -> String? {
        guard let handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY) else {
            DiagnosticsLog.log("MG dlopen failed")
            return nil
        }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "MGCopyAnswer") else { return nil }
        typealias CopyAnswer = @convention(c) (CFString) -> Unmanaged<CFTypeRef>?
        let copyAnswer = unsafeBitCast(symbol, to: CopyAnswer.self)
        guard let value = copyAnswer("SerialNumber" as CFString)?.takeRetainedValue() else { return nil }
        return value as? String
    }

    private static func sysctlSerial() -> String? {
        for name in ["hw.serialnumber", "kern.serialnumber"] {
            var size = 0
            guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { continue }
            var buffer = [CChar](repeating: 0, count: size)
            guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { continue }
            let value = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }
}
