import Foundation
import os

enum AppleStorefrontDiscovery {
    private static let userAgent =
        "Configurator/2.21 (Macintosh; OS X 27.0.1; 26A434) AppleWebKit/0625.2.5.11.6"
    private static let cacheKey = "apple_storefront_discovery_v1"
    private static let ttl: TimeInterval = 24 * 60 * 60
    private static let stateLock = OSAllocatedUnfairLock(initialState: [String: String]())
    private static let loadFlag = OSAllocatedUnfairLock(initialState: false)

    private struct Persisted: Codable {
        var fetchedAt: Date
        var idsByCountry: [String: String]
    }

    static func refreshIfNeeded(for country: String) async {
        let key = country.uppercased()
        guard key.count == 2, isStale(key) else { return }
        _ = try? await storefrontID(for: key)
    }

    static func storefrontID(for country: String) async throws -> String {
        let key = country.uppercased()
        guard key.count == 2 else {
            throw StoreError.unknown("storefront discovery: invalid country")
        }
        var components = URLComponents(string: "https://init.itunes.apple.com/bag.xml")!
        components.queryItems = [
            URLQueryItem(name: "ix", value: "6"),
            URLQueryItem(name: "cc", value: key)
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw StoreError.unknown("storefront discovery: HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let root = plist as? [String: Any] else {
            throw StoreError.unknown("storefront discovery: invalid plist")
        }
        let id: String
        if let number = root["storeFrontId"] as? NSNumber { id = number.stringValue }
        else if let text = root["storeFrontId"] as? String, Int(text) ?? 0 > 0 { id = text }
        else {
            throw StoreError.unknown("storefront discovery: bag has no storeFrontId")
        }
        stateLock.withLock { $0[key] = id }
        persist(id: id, for: key)
        return id
    }

    static func code(for country: String) -> String? {
        let key = country.uppercased()
        loadPersisted()
        let id = stateLock.withLock { $0[key] }
        if let id, !id.isEmpty { return id }
        return Apple.storeFrontCodeMap[key]
    }

    private static func isStale(_ key: String) -> Bool {
        loadPersisted()
        let id = stateLock.withLock { $0[key] }
        guard let id, !id.isEmpty else { return true }
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let persisted = try? JSONDecoder().decode(Persisted.self, from: data) else { return false }
        return Date().timeIntervalSince(persisted.fetchedAt) > ttl
    }

    private static func loadPersisted() {
        let needsLoad = loadFlag.withLock { !$0 }
        guard needsLoad else { return }
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let persisted = try? JSONDecoder().decode(Persisted.self, from: data) else {
            loadFlag.withLock { $0 = true }
            return
        }
        stateLock.withLock { state in
            for (country, id) in persisted.idsByCountry where state[country] == nil {
                state[country] = id
            }
        }
        loadFlag.withLock { $0 = true }
    }

    private static func persist(id: String, for key: String) {
        var ids = [String: String]()
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let persisted = try? JSONDecoder().decode(Persisted.self, from: data) {
            ids = persisted.idsByCountry
        }
        ids[key] = id
        if let encoded = try? JSONEncoder().encode(Persisted(fetchedAt: Date(), idsByCountry: ids)) {
            UserDefaults.standard.set(encoded, forKey: cacheKey)
        }
    }
}
