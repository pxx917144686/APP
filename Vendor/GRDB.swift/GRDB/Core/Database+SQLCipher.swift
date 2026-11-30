#if SQLITE_HAS_CODEC
#if GRDBCIPHER 
import SQLCipher
#elseif SQLCipher
import SQLCipher
#else
#error("No SQLCipher library configured")
#endif
import Foundation

extension Database {
    
    
    
    
    public struct SQLCipherLogTarget: Sendable {
        public var rawValue: String
        public init(rawValue: String) {
            self.rawValue = rawValue
        }
        
        public static let stdout = Self(rawValue: "stdout")
        public static let stderr = Self(rawValue: "stderr")
        public static let device = Self(rawValue: "device")
        public static func file(_ path: String) -> Self { Self(rawValue: path) }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public struct SQLCipherLogLevel: RawRepresentable, Sendable {
        public var rawValue: String
        public init(rawValue: String) {
            self.rawValue = rawValue
        }
        
        public static let none = Self(rawValue: "NONE")
        public static let error = Self(rawValue: "ERROR")
        public static let warn = Self(rawValue: "WARN")
        public static let info = Self(rawValue: "INFO")
        public static let debug = Self(rawValue: "DEBUG")
        public static let trace = Self(rawValue: "TRACE")
    }
    
    
    
    
    public var cipherVersion: String {
        get throws { try String.fetchOne(self, sql: "PRAGMA cipher_version")! }
    }
    
    
    
    
    
    public var cipherFipsStatus: String? {
        get throws { try String.fetchOne(self, sql: "PRAGMA cipher_fips_status") }
    }
    
    
    
    
    
    public var cipherProvider: String? {
        get throws { try String.fetchOne(self, sql: "PRAGMA cipher_provider") }
    }
    
    
    
    
    
    public var cipherProviderVersion: String? {
        get throws { try String.fetchOne(self, sql: "PRAGMA cipher_provider_version") }
    }
    
    
    
    
    
    
    
    
    
    
    public func usePassphrase(_ passphrase: String) throws {
        guard var data = passphrase.data(using: .utf8) else {
            throw DatabaseError(message: "invalid passphrase")
        }
        defer {
            data.resetBytes(in: 0..<data.count)
        }
        try usePassphrase(data)
    }
    
    
    
    
    
    
    
    
    
    
    public func usePassphrase(_ passphrase: Data) throws {
        let code = passphrase.withUnsafeBytes {
            sqlite3_key(sqliteConnection, $0.baseAddress, CInt($0.count))
        }
        guard code == SQLITE_OK else {
            throw DatabaseError(resultCode: code, message: String(cString: sqlite3_errmsg(sqliteConnection)))
        }
    }
    
    
    public func changePassphrase(_ passphrase: String) throws {
        guard var data = passphrase.data(using: .utf8) else {
            throw DatabaseError(message: "invalid passphrase")
        }
        defer {
            data.resetBytes(in: 0..<data.count)
        }
        try changePassphrase(data)
    }
    
    
    public func changePassphrase(_ passphrase: Data) throws {
        
        
        
        
        
        
        
        
        
        let code = passphrase.withUnsafeBytes {
            sqlite3_rekey(sqliteConnection, $0.baseAddress, CInt($0.count))
        }
        guard code == SQLITE_OK else {
            throw DatabaseError(resultCode: code, message: lastErrorMessage)
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func applySQLCipherLicense(_ license: String) throws {
        try execute(sql: "PRAGMA cipher_license = '\(license)'")
    }
    
    
    
    
    
    
    
    
    public func enableCipherLogging(
        logLevel: SQLCipherLogLevel = .debug,
        target: SQLCipherLogTarget = .device
    ) throws {
        
        
        
        let context = SQLGenerationContext(self, argumentsSink: .literalValues)
        try execute(sql: SQL("PRAGMA cipher_log = \(target.rawValue)").sql(context))
        try execute(sql: SQL("PRAGMA cipher_log_level = \(logLevel.rawValue.uppercased())").sql(context))
    }
    
    
    
    
    public func disableCipherLogging() throws {
        try execute(sql: "PRAGMA cipher_log_level = NONE")
    }
    
    internal func validateSQLCipher() throws {
        
        
        
        
        
        
        
        if try String.fetchOne(self, sql: "PRAGMA cipher_version") == nil {
            throw DatabaseError(resultCode: .SQLITE_MISUSE, message: """
                GRDB is not linked against SQLCipher. \
                Check https://discuss.zetetic.net/t/important-advisory-sqlcipher-with-xcode-8-and-new-sdks/1688
                """)
        }
    }
    
    internal func dropAllDatabaseObjects() throws {
        
        
        
        
        
        let foreignKeysEnabled = try Bool.fetchOne(self, sql: "PRAGMA foreign_keys")!
        if foreignKeysEnabled {
            try execute(sql: "PRAGMA foreign_keys = OFF")
        }
        
        try throwingFirstError(
            execute: {
                
                try inTransaction {
                    let sql = "SELECT type, name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'"
                    while let row = try Row.fetchOne(self, sql: sql) {
                        let type: String = row["type"]
                        let name: String = row["name"]
                        try execute(sql: "DROP \(type) \(name.quotedDatabaseIdentifier)")
                    }
                    return .commit
                }
            },
            finally: {
                
                if foreignKeysEnabled {
                    try execute(sql: "PRAGMA foreign_keys = ON")
                }
            })
    }
}

#endif
