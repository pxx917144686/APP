import Foundation
import KeychainAccess

struct KeychainStore: Sendable {
    let service: String

    init(service: String) {
        self.service = service
    }

    private var backend: Keychain {
        Keychain(service: service).accessibility(.afterFirstUnlock)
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
    static let secureStore = KeychainStore(service: "ipadn.securestore")
    static let signing = KeychainStore(service: "com.pxx917144686.App.signing")
}
