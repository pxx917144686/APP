import Foundation

enum AuditSeverity: String, Codable, Sendable, Comparable {
    case secure
    case info
    case warning
    case high

    var rank: Int {
        switch self {
        case .secure: return 0
        case .info: return 1
        case .warning: return 2
        case .high: return 3
        }
    }

    static func < (lhs: AuditSeverity, rhs: AuditSeverity) -> Bool {
        lhs.rank < rhs.rank
    }
}

struct AuditFinding: Codable, Sendable, Identifiable, Hashable {
    var id: String { "\(ruleID)|\(file)|\(line)|\(match.prefix(120))" }
    var ruleID: String
    var ruleName: String
    var severity: AuditSeverity
    var confidence: Int
    var description: String
    var cwe: String
    var owasp: String
    var masvs: String
    var category: String
    var file: String
    var line: Int
    var match: String
    var snippet: String
    var occurrences: Int
    var entropy: Double?
}

struct AuditChecksec: Codable, Sendable {
    var pie: Bool
    var nxHeap: Bool
    var nxStack: Bool
    var allowsStackExec: Bool
    var stackCanary: Bool
    var arc: Bool
    var objc: Bool
    var swift: Bool
    var fairPlayEncrypted: Bool
    var cryptID: Int
    var twoLevelNamespace: Bool
    var weakDefines: Bool
    var codeSigned: Bool
    var rpathCount: Int
    var symbolCount: Int
    var importedCount: Int
}

struct AuditBinaryInfo: Codable, Sendable {
    var archs: [String]
    var platform: String?
    var minOS: String?
    var sdk: String?
    var uuid: String?
    var binaryType: String
    var dylibs: [String]
    var checksec: AuditChecksec?
    var teamID: String?
    var identifier: String?
    var adhoc: Bool
    var entitlementsJSON: String?
}

struct ATSDomainRow: Codable, Sendable {
    var domain: String
    var includesSubdomains: Bool
    var allowsInsecureHTTP: Bool
    var minimumTLSVersion: String?
    var requiresForwardSecrecy: Bool
    var pinnedIdentities: Int
    var issues: [String]
}

struct ATSSummary: Codable, Sendable {
    var allowsArbitraryLoads: Bool
    var allowsLocalNetworking: Bool
    var allowsAnyLoadsCloud: Bool
    var verdict: String
    var domains: [ATSDomainRow]
}

struct AuditProfileInfo: Codable, Sendable {
    var present: Bool
    var name: String?
    var teamName: String?
    var teamIdentifiers: [String]
    var created: Date?
    var expires: Date?
    var provisionedDevices: Int?
    var distribution: String
    var certificateCount: Int
    var entitlementsJSON: String?
}

struct AuditTracker: Codable, Sendable, Identifiable, Hashable {
    var id: String { name }
    var name: String
    var category: String
    var matchedPattern: String
}

struct AuditGroup: Codable, Sendable, Identifiable {
    var id: String { ruleID }
    var ruleID: String
    var ruleName: String
    var severity: AuditSeverity
    var description: String
    var cwe: String
    var owasp: String
    var masvs: String
    var category: String
    var avgConfidence: Int
    var instances: [AuditFinding]
}

struct AuditPermissionRow: Codable, Sendable, Identifiable, Hashable {
    var id: String { key }
    var key: String
    var label: String
    var text: String
}

struct IPASecurityReport: Codable, Sendable {
    var appName: String
    var bundleID: String
    var version: String
    var minOSVersion: String?
    var ipaName: String
    var ipaSize: Int64
    var score: Int
    var binary: AuditBinaryInfo?
    var checksec: AuditChecksec?
    var profile: AuditProfileInfo
    var ats: ATSSummary
    var groups: [AuditGroup]
    var findings: [AuditFinding]
    var trackers: [AuditTracker]
    var permissions: [AuditPermissionRow]
    var urlSchemes: [String]
    var topURLs: [String]
    var emails: [String]
    var filesScanned: Int
    var fileCount: Int
    var databaseFiles: [String]
    var certificateFiles: [String]
    var entitlementRisks: [AuditFinding]
    var date: Date
}

enum AuditSeverityOrder {
    static let all: [AuditSeverity] = [.high, .warning, .info, .secure]
}
