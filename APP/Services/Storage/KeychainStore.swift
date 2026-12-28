import Foundation
@preconcurrency import KeychainAccess

struct KeychainStore: Sendable {
    let service: String
    private let accessibility: Accessibility

    init(service: String, accessibility: Accessibility = .afterFirstUnlock) {
        self.service = service
        self.accessibility = accessibility
    }

    private var backend: Keychain {
        Keychain(service: service).accessibility(accessibility)
    }

    func string(for key: String) -> String? {
        (try? backend.get(key)) ?? nil
    }

    func data(for key: String) -> Data? {
        (try? backend.getData(key)) ?? nil
    }

    @discardableResult
    func set(_ value: String?, for key: String) -> Bool {
        guard let value, !value.isEmpty else {
            remove(key)
            return true
        }
        do {
            try backend.set(value, key: key)
            return true
        } catch {
            return false
        }
    }

    func set(_ data: Data, for key: String) throws {
        try backend.set(data, key: key)
    }

    func remove(_ key: String) {
        try? backend.remove(key)
    }

    func contains(_ key: String) -> Bool {
        (try? backend.contains(key)) ?? false
    }

    func keys() -> [String] {
        backend.allKeys()
    }
}

enum KeychainService {
    static let secureStore = KeychainStore(service: "app.securestore")
    static let credentials = KeychainStore(service: "app.credentials",
                                           accessibility: .whenUnlockedThisDeviceOnly)
    static let signing = KeychainStore(service: "com.pxx917144686.App.signing")
}
