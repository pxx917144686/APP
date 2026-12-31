import Foundation
import GRDB

enum DelistedAppDatabase {
    struct Entry: Codable, Equatable, Identifiable {
        var bundleId: String
        var trackId: Int
        var name: String
        var aliases: [String]
        var artistName: String?
        var version: String?
        var iconURL: String?
        var ownedEmail: String?
        var source: String
        var discoveredAt: Date
        var lastCheckedAt: Date?
        var live: Bool?
        var id: String { bundleId }
    }

    private static let bundledImportKey = "delisted_db_bundled_imported_v1"
    private static let multiRegionResetKey = "delisted_db_multiregion_v2"

    static let shared: DatabaseQueue? = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "APP", isDirectory: true)
            .appendingPathComponent("DelistedApps", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let db = try? DatabaseQueue(path: dir.appendingPathComponent("delisted.sqlite").path) else { return nil }
        try? db.write { conn in
            try conn.create(table: "delisted_apps", ifNotExists: true) { table in
                table.column("bundleId", .text).notNull().primaryKey()
                table.column("trackId", .integer).defaults(to: 0)
                table.column("name", .text).notNull()
                table.column("aliases", .text)
                table.column("artistName", .text)
                table.column("version", .text)
                table.column("iconURL", .text)
                table.column("ownedEmail", .text)
                table.column("source", .text).notNull().defaults(to: "manual")
                table.column("discoveredAt", .double).notNull()
                table.column("lastCheckedAt", .double)
                table.column("live", .boolean)
            }
            try? conn.execute(sql: "ALTER TABLE delisted_apps ADD COLUMN live INTEGER")
            try conn.create(index: "delisted_apps_track_id",
                            on: "delisted_apps", columns: ["trackId"], ifNotExists: true)
            if !UserDefaults.standard.bool(forKey: multiRegionResetKey) {
                try? conn.execute(sql: "UPDATE delisted_apps SET live = NULL")
                UserDefaults.standard.set(true, forKey: multiRegionResetKey)
            }
        }
        migrateBundledDirectoryIfNeeded(db)
        importBundledIconCacheIfNeeded(db)
        return db
    }()

    static func upsert(_ entry: Entry) {
        guard let db = shared, !entry.bundleId.isEmpty, !entry.name.isEmpty else { return }
        let liveValue: Int? = entry.live.map { $0 ? 1 : 0 }
        try? db.write { conn in
            try conn.execute(sql: """
                INSERT INTO delisted_apps
                    (bundleId, trackId, name, aliases, artistName, version, iconURL,
                     ownedEmail, source, discoveredAt, lastCheckedAt, live)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(bundleId) DO UPDATE SET
                    trackId = MAX(excluded.trackId, delisted_apps.trackId),
                    name = excluded.name,
                    aliases = COALESCE(excluded.aliases, delisted_apps.aliases),
                    artistName = COALESCE(excluded.artistName, delisted_apps.artistName),
                    version = COALESCE(NULLIF(excluded.version, ''), delisted_apps.version),
                    iconURL = COALESCE(NULLIF(excluded.iconURL, ''), delisted_apps.iconURL),
                    ownedEmail = CASE
                        WHEN excluded.ownedEmail IS NULL THEN delisted_apps.ownedEmail
                        WHEN delisted_apps.ownedEmail IS NULL THEN LOWER(excluded.ownedEmail)
                        WHEN INSTR('|' || LOWER(delisted_apps.ownedEmail) || '|', '|' || LOWER(excluded.ownedEmail) || '|') > 0 THEN delisted_apps.ownedEmail
                        ELSE LOWER(delisted_apps.ownedEmail) || '|' || LOWER(excluded.ownedEmail)
                    END,
                    lastCheckedAt = COALESCE(excluded.lastCheckedAt, delisted_apps.lastCheckedAt),
                    live = COALESCE(excluded.live, delisted_apps.live)
                """, arguments: [
                    entry.bundleId, entry.trackId, entry.name,
                    entry.aliases.isEmpty ? nil : entry.aliases.joined(separator: "\u{1F}"),
                    entry.artistName, entry.version, entry.iconURL,
                    entry.ownedEmail, entry.source,
                    entry.discoveredAt.timeIntervalSince1970,
                    entry.lastCheckedAt?.timeIntervalSince1970,
                    liveValue
                ])
        }
    }

    static func markChecked(bundleId: String, at date: Date = Date()) {
        guard let db = shared else { return }
        try? db.write { conn in
            try conn.execute(sql: """
                UPDATE delisted_apps SET lastCheckedAt = ? WHERE bundleId = ?
                """, arguments: [date.timeIntervalSince1970, bundleId])
        }
    }

    static func remove(bundleId: String) {
        guard let db = shared else { return }
        _ = try? db.write { conn in
            try conn.execute(sql: "DELETE FROM delisted_apps WHERE bundleId = ?",
                             arguments: [bundleId])
        }
    }

    static func search(term: String, limit: Int = 30) -> [Entry] {
        let needle = NameDirectory.normalized(term)
        guard !needle.isEmpty else { return [] }
        return all()
            .map { entry in
                (entry, score(entry: entry, needle: needle))
            }
            .filter { $0.1 > 0 }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.discoveredAt > rhs.0.discoveredAt
            }
            .prefix(limit)
            .map { $0.0 }
    }

    static func entry(bundleId: String) -> Entry? {
        guard let db = shared else { return nil }
        return try? db.read { conn in
            try Entry.fetchOne(conn, sql: "SELECT * FROM delisted_apps WHERE bundleId = ?",
                               arguments: [bundleId])
        }
    }

    static func all() -> [Entry] {
        guard let db = shared else { return [] }
        return (try? db.read { conn in
            try Entry.fetchAll(conn, sql: "SELECT * FROM delisted_apps ORDER BY discoveredAt DESC")
        }) ?? []
    }

    static func count() -> Int {
        guard let db = shared else { return 0 }
        return (try? db.read { conn in
            try Int.fetchOne(conn, sql: "SELECT COUNT(*) FROM delisted_apps")
        }) ?? 0
    }

    private static func score(entry: Entry, needle: String) -> Int {
        let names = [entry.name] + entry.aliases
        var best = 0
        for candidate in names {
            let normalized = NameDirectory.normalized(candidate)
            guard !normalized.isEmpty else { continue }
            if normalized == needle { return 100 }
            if normalized.hasPrefix(needle) { best = max(best, 80) }
            if normalized.contains(needle) || needle.contains(normalized) { best = max(best, 50) }
        }
        let bundle = NameDirectory.normalized(entry.bundleId)
        if !bundle.isEmpty, bundle.contains(needle) { best = max(best, 40) }
        return best
    }

    static func seedFromOwned(_ owned: [OwnedApp], accountEmail: String?) {
        guard let db = shared else { return }
        let now = Date().timeIntervalSince1970
        try? db.write { conn in
            for app in owned {
                guard !app.bundleID.isEmpty, !app.name.isEmpty else { continue }
                try conn.execute(sql: """
                    INSERT INTO delisted_apps
                        (bundleId, trackId, name, artistName, version, iconURL,
                         ownedEmail, source, discoveredAt)
                    VALUES (?, ?, ?, ?, ?, ?, ?, 'purchase-scan', ?)
                    ON CONFLICT(bundleId) DO UPDATE SET
                        ownedEmail = CASE
                            WHEN excluded.ownedEmail IS NULL THEN delisted_apps.ownedEmail
                            WHEN delisted_apps.ownedEmail IS NULL THEN LOWER(excluded.ownedEmail)
                            WHEN INSTR('|' || LOWER(delisted_apps.ownedEmail) || '|', '|' || LOWER(excluded.ownedEmail) || '|') > 0 THEN delisted_apps.ownedEmail
                            ELSE LOWER(delisted_apps.ownedEmail) || '|' || LOWER(excluded.ownedEmail)
                        END,
                        version = COALESCE(NULLIF(excluded.version, ''), delisted_apps.version),
                        iconURL = COALESCE(excluded.iconURL, delisted_apps.iconURL)
                    """, arguments: [
                        app.bundleID,
                        Int(app.id) ?? 0,
                        app.name,
                        nil,
                        app.version,
                        app.iconURL?.absoluteString,
                        accountEmail,
                        now
                    ])
            }
        }
    }

    static func confirmedEntries(email: String?) -> [Entry] {
        guard let db = shared else { return [] }
        let key = (email ?? "").lowercased()
        return (try? db.read { conn in
            try Entry.fetchAll(conn, sql: """
                SELECT * FROM delisted_apps
                WHERE live = 0 OR (live IS NULL AND source IN ('bundled', 'agzy', 'search-miss'))
                ORDER BY
                    CASE WHEN ownedEmail IS NOT NULL AND INSTR('|' || LOWER(ownedEmail) || '|', '|' || ? || '|') > 0 THEN 0 ELSE 1 END,
                    CASE WHEN live = 0 THEN 0 ELSE 1 END,
                    discoveredAt DESC
                """, arguments: [key])
        }) ?? []
    }

    static func unverifiedOwned(email: String?, limit: Int) -> [Entry] {
        guard let db = shared, limit > 0 else { return [] }
        let key = (email ?? "").lowercased()
        return (try? db.read { conn in
            try Entry.fetchAll(conn, sql: """
                SELECT * FROM delisted_apps
                WHERE trackId > 0 AND live IS NULL AND ownedEmail IS NOT NULL
                  AND (? = '' OR INSTR('|' || LOWER(ownedEmail) || '|', '|' || ? || '|') > 0)
                ORDER BY trackId ASC
                LIMIT ?
                """, arguments: [key, key, limit])
        }) ?? []
    }

    static func unverifiedOwnedCount(email: String?) -> Int {
        guard let db = shared else { return 0 }
        let key = (email ?? "").lowercased()
        return (try? db.read { conn in
            try Int.fetchOne(conn, sql: """
                SELECT COUNT(*) FROM delisted_apps
                WHERE trackId > 0 AND live IS NULL AND ownedEmail IS NOT NULL
                  AND (? = '' OR INSTR('|' || LOWER(ownedEmail) || '|', '|' || ? || '|') > 0)
                """, arguments: [key, key])
        }) ?? 0
    }

    static func ownedCandidateCount(email: String?) -> Int {
        guard let db = shared else { return 0 }
        let key = (email ?? "").lowercased()
        return (try? db.read { conn in
            try Int.fetchOne(conn, sql: """
                SELECT COUNT(*) FROM delisted_apps
                WHERE ownedEmail IS NOT NULL
                  AND (? = '' OR INSTR('|' || LOWER(ownedEmail) || '|', '|' || ? || '|') > 0)
                """, arguments: [key, key])
        }) ?? 0
    }

    static func markVerifiedBatch(liveIds: Set<Int>, checkedIds: Set<Int>, at date: Date = Date()) {
        guard let db = shared, !checkedIds.isEmpty else { return }
        let ts = date.timeIntervalSince1970
        let delistedIds = checkedIds.subtracting(liveIds)
        try? db.write { conn in
            for trackId in liveIds {
                try conn.execute(
                    sql: "UPDATE delisted_apps SET live = 1, lastCheckedAt = ? WHERE trackId = ?",
                    arguments: [ts, trackId]
                )
            }
            for trackId in delistedIds {
                try conn.execute(
                    sql: "UPDATE delisted_apps SET live = 0, lastCheckedAt = ? WHERE trackId = ?",
                    arguments: [ts, trackId]
                )
            }
        }
    }

    static func entry(forTrackId trackId: Int) -> Entry? {
        guard let db = shared, trackId > 0 else { return nil }
        return try? db.read { conn in
            try Entry.fetchOne(conn, sql: "SELECT * FROM delisted_apps WHERE trackId = ? LIMIT 1", arguments: [trackId])
        }
    }

    static func delistedMissingIcons(email: String?, limit: Int) -> [Entry] {
        guard let db = shared, limit > 0 else { return [] }
        let key = (email ?? "").lowercased()
        return (try? db.read { conn in
            try Entry.fetchAll(conn, sql: """
                SELECT * FROM delisted_apps
                WHERE trackId > 0
                  AND (iconURL IS NULL OR iconURL = '')
                  AND (? = '' OR ownedEmail IS NULL OR INSTR('|' || LOWER(ownedEmail) || '|', '|' || ? || '|') > 0)
                ORDER BY
                    CASE WHEN ownedEmail IS NOT NULL AND INSTR('|' || LOWER(ownedEmail) || '|', '|' || ? || '|') > 0 THEN 0 ELSE 1 END,
                    discoveredAt DESC,
                    trackId DESC
                LIMIT ?
                """, arguments: [key, key, key, limit])
        }) ?? []
    }

    static func updateIcons(_ iconsByTrackId: [Int: String]) {
        guard let db = shared, !iconsByTrackId.isEmpty else { return }
        try? db.write { conn in
            for (trackId, iconURL) in iconsByTrackId where trackId > 0 && !iconURL.isEmpty {
                try conn.execute(
                    sql: "UPDATE delisted_apps SET iconURL = ? WHERE trackId = ? AND (iconURL IS NULL OR iconURL = '')",
                    arguments: [iconURL, trackId]
                )
            }
        }
    }

    static func iconsByBundleId() -> [String: String] {
        guard let db = shared else { return [:] }
        return (try? db.read { conn in
            var map: [String: String] = [:]
            let rows = try Row.fetchAll(
                conn,
                sql: "SELECT bundleId, iconURL FROM delisted_apps WHERE iconURL IS NOT NULL AND iconURL != ''"
            )
            for row in rows {
                if let bid: String = row["bundleId"], let url: String = row["iconURL"], !bid.isEmpty, !url.isEmpty {
                    map[bid] = url
                }
            }
            return map
        }) ?? [:]
    }

    static func setLive(bundleId: String, live: Bool) {
        guard let db = shared else { return }
        try? db.write { conn in
            try conn.execute(
                sql: "UPDATE delisted_apps SET live = ?, lastCheckedAt = ? WHERE bundleId = ?",
                arguments: [live ? 1 : 0, Date().timeIntervalSince1970, bundleId]
            )
        }
    }

    static func resetVerificationForRescan(email: String?) {
        guard let db = shared else { return }
        let key = (email ?? "").lowercased()
        try? db.write { conn in
            try conn.execute(
                sql: """
                    UPDATE delisted_apps SET live = NULL
                    WHERE ownedEmail IS NOT NULL
                      AND (? = '' OR INSTR('|' || LOWER(ownedEmail) || '|', '|' || ? || '|') > 0)
                    """,
                arguments: [key, key]
            )
        }
    }

    private static func importBundledIconCacheIfNeeded(_ db: DatabaseQueue) {
        let key = "delisted_icon_cache_v1"
        guard !UserDefaults.standard.bool(forKey: key),
              let url = Bundle.main.url(forResource: "delisted-icon-cache", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else {
            UserDefaults.standard.set(true, forKey: key)
            return
        }
        var icons: [Int: String] = [:]
        for (k, v) in map {
            guard let tid = Int(k), tid > 0, !v.isEmpty else { continue }
            icons[tid] = v
        }
        var updated = 0
        if !icons.isEmpty {
            try? db.write { conn in
                for (trackId, iconURL) in icons {
                    try conn.execute(
                        sql: "UPDATE delisted_apps SET iconURL = ? WHERE trackId = ? AND (iconURL IS NULL OR iconURL = '')",
                        arguments: [iconURL, trackId]
                    )
                    updated += try Int.fetchOne(conn, sql: "SELECT changes()") ?? 0
                }
            }
        }
        if updated > 0 {
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    private static func migrateBundledDirectoryIfNeeded(_ db: DatabaseQueue) {
        guard !UserDefaults.standard.bool(forKey: bundledImportKey) else { return }
        guard let url = Bundle.main.url(forResource: "app-name-directory", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([NameDirectoryEntry].self, from: data),
              !decoded.isEmpty else {
            UserDefaults.standard.set(true, forKey: bundledImportKey)
            return
        }
        let now = Date().timeIntervalSince1970
        try? db.write { conn in
            for entry in decoded {
                let bundleId = "bundled:\(entry.id)"
                try conn.execute(sql: """
                    INSERT OR IGNORE INTO delisted_apps
                        (bundleId, trackId, name, aliases, source, discoveredAt, live)
                    VALUES (?, ?, ?, ?, 'bundled', ?, 0)
                    """, arguments: [
                        bundleId, Int(entry.id) ?? 0, entry.name,
                        entry.aliases?.joined(separator: "\u{1F}"),
                        now
                    ])
            }
        }
        UserDefaults.standard.set(true, forKey: bundledImportKey)
    }
}

extension DelistedAppDatabase.Entry: FetchableRecord, PersistableRecord {
    init(row: Row) {
        bundleId = row["bundleId"] ?? ""
        trackId = row["trackId"] ?? 0
        name = row["name"] ?? ""
        aliases = (row["aliases"] as String?)?
            .split(separator: "\u{1F}").map(String.init) ?? []
        artistName = row["artistName"]
        version = row["version"]
        iconURL = row["iconURL"]
        ownedEmail = row["ownedEmail"]
        source = row["source"] ?? "manual"
        discoveredAt = Date(timeIntervalSince1970: row["discoveredAt"] ?? 0)
        lastCheckedAt = (row["lastCheckedAt"] as Double?).map { Date(timeIntervalSince1970: $0) }
        live = (row["live"] as Int?).map { $0 != 0 }
    }

    func encode(to container: inout PersistenceContainer) {
        container["bundleId"] = bundleId
        container["trackId"] = trackId
        container["name"] = name
        container["aliases"] = aliases.isEmpty ? nil : aliases.joined(separator: "\u{1F}")
        container["artistName"] = artistName
        container["version"] = version
        container["iconURL"] = iconURL
        container["ownedEmail"] = ownedEmail
        container["source"] = source
        container["discoveredAt"] = discoveredAt.timeIntervalSince1970
        container["lastCheckedAt"] = lastCheckedAt?.timeIntervalSince1970
        container["live"] = live.map { $0 ? 1 : 0 }
    }
}
