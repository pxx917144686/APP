import Foundation

enum SigningDeviceUDID {
    static func normalized(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func isValid(_ raw: String) -> Bool {
        let value = normalized(raw)
        guard !value.isEmpty else { return false }
        let modern = value.range(of: "^[0-9A-F]{8}-[0-9A-F]{16}$", options: .regularExpression) != nil
        let legacy = value.range(of: "^[0-9A-F]{40}$", options: .regularExpression) != nil
        return modern || legacy
    }
}
