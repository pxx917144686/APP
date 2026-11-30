import Foundation
import GRDB

enum SigningDatabase {
    static let shared: DatabaseQueue? = {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Signing", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("signing.sqlite")
        guard let db = try? DatabaseQueue(path: url.path) else { return nil }
        try? db.write { conn in
            try conn.create(table: "signing_item") { table in
                table.column("collection", .text).notNull()
                table.column("key", .text).notNull()
                table.column("payload", .blob).notNull()
                table.column("sort", .double).notNull().defaults(to: 0)
                table.primaryKey(["collection", "key"])
            }
            try conn.create(
                index: "signing_item_sort",
                on: "signing_item",
                columns: ["collection", "sort"]
            )
        }
        return db
    }()

    static func load<T: Decodable>(
        _ type: T.Type,
        collection: String,
        limit: Int? = nil
    ) -> [T]? {
        guard let db = shared else { return nil }
        return try? db.read { conn in
            var sql = """
                SELECT payload FROM signing_item
                WHERE collection = ?
                ORDER BY sort DESC
                """
            if let limit {
                sql += " LIMIT \(max(0, limit))"
            }
            let request = SQLRequest(sql: sql, arguments: [collection])
            let rows = try Row.fetchAll(conn, request)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return rows.compactMap { row in
                guard let data = row["payload"] as? Data else { return nil }
                return try? decoder.decode(T.self, from: data)
            }
        }
    }

    static func save<T: Encodable>(
        _ items: [T],
        collection: String,
        key: (T) -> String,
        sort: (T) -> Double
    ) {
        guard let db = shared else { return }
        try? db.write { conn in
            try conn.execute(
                sql: "DELETE FROM signing_item WHERE collection = ?",
                arguments: [collection]
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            for item in items {
                let data = try encoder.encode(item)
                try conn.execute(
                    sql: """
                        INSERT INTO signing_item (collection, key, payload, sort)
                        VALUES (?, ?, ?, ?)
                        """,
                    arguments: [collection, key(item), data, sort(item)]
                )
            }
        }
    }

    static func isEmpty(collection: String) -> Bool {
        guard let db = shared else { return true }
        let count = try? db.read { conn in
            let request = SQLRequest(
                sql: "SELECT COUNT(*) FROM signing_item WHERE collection = ?",
                arguments: [collection]
            )
            return try Int.fetchOne(conn, request) ?? 0
        }
        return (count ?? 0) == 0
    }

    static func legacyJSON(named filename: String, in directory: URL) -> Data? {
        let url = directory.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func markMigrated(filename: String, in directory: URL) {
        let source = directory.appendingPathComponent(filename)
        let backup = source.deletingPathExtension().appendingPathExtension("migrated")
        try? FileManager.default.moveItem(at: source, to: backup)
    }
}
