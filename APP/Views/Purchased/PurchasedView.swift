import SwiftUI
import Combine

struct PurchasedView: View {
    var onClose: (() -> Void)? = nil

    @EnvironmentObject var appStore: AppStore
    @Environment(ThemeManager.self) var themeManager
    @State private var apps: [OwnedApp] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var query = ""

    private var appLayers: [GlassSearchLayer] {
        let snapshot = apps
        return [
            GlassSearchLayer(
                value: "apps",
                label: "purchased_title".localized,
                icon: "bag.fill",
                search: { term in
                    let needle = term.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !needle.isEmpty else { return [] }
                    return snapshot
                        .filter {
                            $0.name.localizedCaseInsensitiveContains(needle)
                                || $0.bundleID.localizedCaseInsensitiveContains(needle)
                        }
                        .prefix(12)
                        .map { app in
                            GlassSearchItem(
                                value: app.bundleID,
                                label: app.name,
                                description: app.bundleID,
                                keywords: [app.name]
                            )
                        }
                }
            )
        ]
    }

    private var filtered: [OwnedApp] {
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        ZStack {
            LiquidGlassBackdrop()
                .environment(themeManager)
                .ignoresSafeArea()

            Group {
            if let account = appStore.selectedAccount {
                content(account: account)
            } else {
                hint("please_login_first".localized, systemImage: "person.crop.circle.badge.exclamationmark")
            }
        }
        .toolbar(onClose == nil ? .hidden : .visible, for: .navigationBar)
            .task(id: appStore.selectedAccount?.email) {
                if let account = appStore.selectedAccount {
                    await load(account)
                }
            }
        }
    }

    private var searchField: some View {
        GlassSearch(
            label: "search".localized,
            placeholder: "purchased_search_placeholder".localized,
            layers: appLayers,
            limit: 6,
            onAction: { item in
                query = item.label
            },
            onQueryChange: { newValue in
                query = newValue
            }
        )
    }

    @ViewBuilder
    private func content(account: Account) -> some View {
        if isLoading && apps.isEmpty {
            ProgressView("purchased_syncing".localized)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 44)).foregroundColor(themeManager.textSecondary)
                Text(errorText).multilineTextAlignment(.center).foregroundColor(themeManager.textSecondary)
                Button("retry".localized) { Task { await load(account, force: true) } }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if apps.isEmpty {
            hint("purchased_empty".localized, systemImage: "bag")
        } else {
            VStack(spacing: 0) {
                searchField
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)

                if filtered.isEmpty {
                    hint("no_results".localized, systemImage: "magnifyingglass")
                } else {
                    PurchasedListView(items: filtered, onRefresh: {
                        await load(account, force: true)
                        SoundEffects.play(.refresh)
                    }, onDownload: { app in
                        download(app)
                    })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func load(_ account: Account, force: Bool = false) async {
        if isLoading { return }
        isLoading = true
        errorText = nil

        let key = account.dsPersonId

        if !force, let cached = PurchasedListCache.shared.list(for: key), !cached.isEmpty {
            apps = Self.hydrateIcons(cached)
            isLoading = false
            if apps.contains(where: { $0.iconURL == nil }) {
                let country = account.countryCode.isEmpty ? "cn" : account.countryCode.lowercased()
                await resolveMissingIconsStreaming(country: country, cacheKey: key)
            }
            return
        }

        do {
            var list = try await PurchaseHistoryService.ownedApps(account: account)
            AppDirectory.shared.record(owned: list)

            DelistedAppDatabase.seedFromOwned(list, accountEmail: account.email)
            list = Self.hydrateIcons(list)
            apps = list
            PurchasedListCache.shared.store(list, for: key)
            let country = account.countryCode.isEmpty ? "cn" : account.countryCode.lowercased()
            await resolveMissingIconsStreaming(country: country, cacheKey: key)
            isLoading = false
        } catch {
            if apps.isEmpty { errorText = error.localizedDescription }
            isLoading = false
        }
    }

    private static func hydrateIcons(_ list: [OwnedApp]) -> [OwnedApp] {
        var result = list
        let dbIcons = DelistedAppDatabase.iconsByBundleId()
        for index in result.indices where result[index].iconURL == nil {
            if let cached = PurchasedIconCache.shared.icon(for: result[index].id) {
                result[index].iconURL = cached
            } else if let raw = dbIcons[result[index].bundleID], let parsed = URL(string: raw) {
                result[index].iconURL = parsed
                PurchasedIconCache.shared.store(parsed, for: result[index].id)
            }
        }
        return result
    }

    private func resolveMissingIconsStreaming(country: String, cacheKey: String) async {
        var working = apps
        var missingIndices = working.indices.filter { working[$0].iconURL == nil }
        guard !missingIndices.isEmpty else { return }

        let normalizedCountry = country.lowercased()
        let passes = normalizedCountry == "us" ? ["us"] : [normalizedCountry, "us"]
        for pass in passes {
            if Task.isCancelled { break }
            let ids = missingIndices.compactMap { Int(working[$0].id) }
            guard !ids.isEmpty else { break }
            let chunks = stride(from: 0, to: ids.count, by: 100).map {
                Array(ids[$0..<min($0 + 100, ids.count)])
            }
            var passChanged = false
            for batchStart in stride(from: 0, to: chunks.count, by: 6) {
                if Task.isCancelled { break }
                let slice = Array(chunks[batchStart..<min(batchStart + 6, chunks.count)])
                let found = await withTaskGroup(of: [String: URL].self) { group in
                    for chunk in slice {
                        group.addTask { await Self.fetchIconChunk(chunk, country: pass) }
                    }
                    var merged: [String: URL] = [:]
                    for await part in group {
                        merged.merge(part) { _, new in new }
                    }
                    return merged
                }
                if !found.isEmpty {
                    for idx in missingIndices {
                        if let url = found[working[idx].id] {
                            working[idx].iconURL = url
                            PurchasedIconCache.shared.store(url, for: working[idx].id)
                            passChanged = true
                        }
                    }
                    apps = working
                }
            }
            missingIndices = working.indices.filter { working[$0].iconURL == nil }
            if passChanged {
                PurchasedListCache.shared.store(working, for: cacheKey)
                PurchasedIconCache.shared.flush()
            }
            if missingIndices.isEmpty { break }
        }
    }

    private static func fetchIconChunk(_ ids: [Int], country: String) async -> [String: URL] {
        let joined = ids.map(String.init).joined(separator: ",")
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(joined)&country=\(country)&entity=software") else { return [:] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return [:] }
        var map: [String: URL] = [:]
        for item in results {
            guard let trackId = item["trackId"] as? Int,
                  let artwork = item["artworkUrl100"] as? String else { continue }
            let large = artwork.replacingOccurrences(of: "100x100bb", with: "512x512bb")
            if let parsed = URL(string: large) ?? URL(string: artwork) {
                map[String(trackId)] = parsed
            }
        }
        return map
    }
    private func download(_ app: OwnedApp) {
        guard let idInt = Int(app.id) else { return }
        let downloadId = UnifiedDownloadManager.shared.addDownload(
            bundleIdentifier: app.bundleID,
            name: app.name,
            version: app.version.isEmpty ? "latest" : app.version,
            identifier: idInt,
            iconURL: app.iconURL?.absoluteString,
            versionId: nil
        )
        if let request = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == downloadId }) {
            SoundEffects.play(.charge)
            UnifiedDownloadManager.shared.startDownload(for: request)
        }
    }
    private func hint(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: systemImage).font(.system(size: 48)).foregroundColor(themeManager.textSecondary)
            Text(text).foregroundColor(themeManager.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
final class PurchasedListCache: @unchecked Sendable {
    static let shared = PurchasedListCache()
    private let lock = NSLock()
    private var lists: [String: [OwnedApp]] = [:]
    private let maxAge: TimeInterval = 24 * 60 * 60
    private func diskKey(_ key: String) -> String { "purchased_\(key)" }
    func list(for key: String) -> [OwnedApp]? {
        lock.lock()
        if let hit = lists[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let persisted = DiskCache.shared.read([OwnedApp].self, key: diskKey(key), maxAge: maxAge),
              !persisted.isEmpty else { return nil }
        lock.lock(); lists[key] = persisted; lock.unlock()
        return persisted
    }
    func store(_ apps: [OwnedApp], for key: String) {
        guard !apps.isEmpty else { return }
        lock.lock(); lists[key] = apps; lock.unlock()
        DiskCache.shared.write(apps, key: diskKey(key))
    }
}
final class PurchasedIconCache: @unchecked Sendable {
    static let shared = PurchasedIconCache()
    private let lock = NSLock()
    private var icons: [String: String] = [:]
    private var dirty = false
    private var lastFlush = Date()
    private let fileURL: URL
    private let legacyURL: URL
    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        fileURL = support.appendingPathComponent("purchased_icons.json")
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        legacyURL = caches.appendingPathComponent("purchased_icons.json")
        for url in [fileURL, legacyURL] {
            if let data = try? Data(contentsOf: url),
               let stored = try? JSONDecoder().decode([String: String].self, from: data) {
                icons = stored
                if url == legacyURL {
                    dirty = true
                    flush()
                }
                break
            }
        }
    }
    func icon(for id: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        return icons[id].flatMap(URL.init(string:))
    }
    func allIcons() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        return icons
    }
    func store(_ url: URL, for id: String) {
        let value = url.absoluteString
        var due = false
        lock.lock()
        if icons[id] != value {
            icons[id] = value
            dirty = true
        }
        if dirty, Date().timeIntervalSince(lastFlush) >= 2.0 {
            due = true
        }
        lock.unlock()
        if due { flush() }
    }
    func flush() {
        lock.lock()
        guard dirty else { lock.unlock(); return }
        dirty = false
        lastFlush = Date()
        let snapshot = icons
        lock.unlock()
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
