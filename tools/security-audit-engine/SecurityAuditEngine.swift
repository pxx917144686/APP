import Foundation
import ZIPFoundation

enum SecurityAuditError: LocalizedError {
    case notAnIPA
    case noPayload
    case infoPlistMissing
    case binaryMissing

    var errorDescription: String? {
        switch self {
        case .notAnIPA: return "invalid_ipa_file".localized
        case .noPayload: return "sign_err_no_payload".localized
        case .infoPlistMissing: return "decrypt_err_not_ipa".localized
        case .binaryMissing: return "dc_err_no_binary".localized
        }
    }
}

final class SecurityAuditEngine: @unchecked Sendable {
    typealias Progress = @Sendable (_ stageKey: String, _ percent: Double) -> Void

    struct ATSRuleOutput {
        var summary: ATSSummary
        var findings: [AuditFinding]
    }

    let ipaURL: URL

    init(ipaURL: URL) {
        self.ipaURL = ipaURL
    }

    func audit(progress: @escaping Progress) throws -> IPASecurityReport {
        guard let zip = ZipReader(url: ipaURL) else {
            throw SecurityAuditError.notAnIPA
        }
        progress("audit_stage_open", 0.04)

        let appDir = Self.appDirectory(in: zip)
        guard let appDir else {
            throw SecurityAuditError.noPayload
        }
        let infoPath = appDir + "Info.plist"
        guard let infoData = zip.data(named: infoPath) else {
            throw SecurityAuditError.infoPlistMissing
        }
        guard let info = Self.plist(infoData) as? [String: Any] else {
            throw SecurityAuditError.infoPlistMissing
        }

        let appName = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? Self.appDirComponents(appDir).last ?? ""
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? ""
        let version = (info["CFBundleShortVersionString"] as? String) ?? ""
        let minOS = (info["MinimumOSVersion"] as? String) ?? ""
        progress("audit_stage_info", 0.10)

        let permissions = AuditRuleBook.permissionKeys.compactMap { pair -> AuditPermissionRow? in
            guard let text = info[pair.key] as? String else { return nil }
            return AuditPermissionRow(key: pair.key, label: pair.label, text: text)
        }
        var urlSchemes: [String] = []
        if let urlTypes = info["CFBundleURLTypes"] as? [[String: Any]] {
            for entry in urlTypes {
                if let schemes = entry["CFBundleURLSchemes"] as? [String] {
                    urlSchemes.append(contentsOf: schemes)
                }
            }
        }
        let atsDict = info["NSAppTransportSecurity"] as? [String: Any] ?? [:]

        var profileInfo = Self.readProfile(zip: zip, appDir: appDir)
        progress("audit_stage_profile", 0.16)

        let allFiles = zip.entries.filter { !$0.isDirectory }
        var textFiles: [ZipEntry] = []
        var databaseFiles: [String] = []
        var certificateFiles: [String] = []
        var frameworkPaths: [String] = []
        for entry in allFiles {
            let name = (entry.filename as NSString).lastPathComponent
            let ext = (name as NSString).pathExtension.lowercased()
            if AuditRuleBook.databaseExtensions.contains(ext) {
                databaseFiles.append(entry.filename)
            } else if AuditRuleBook.certificateExtensions.contains(ext) {
                certificateFiles.append(entry.filename)
            }
            if AuditRuleBook.textExtensions.contains(ext) {
                textFiles.append(entry)
            }
            if entry.filename.hasPrefix(appDir + "Frameworks/") {
                frameworkPaths.append(entry.filename)
            }
        }

        var findings: [AuditFinding] = []
        var collectedURLs: [String] = []
        var collectedEmails: [String] = []
        var scanned = 0
        for entry in textFiles {
            if Task.isCancelled { throw CancellationError() }
            guard entry.uncompressedSize <= 12_000_000 else { continue }
            guard let data = zip.data(named: entry.filename) else { continue }
            scanned += 1
            if scanned % 12 == 0 || scanned == textFiles.count {
                progress("audit_stage_files", 0.18 + 0.30 * Double(scanned) / Double(max(1, textFiles.count)))
            }
            let content = AuditContentIndex(Self.decodeText(data))
            guard !content.text.isEmpty else { continue }
            findings.append(contentsOf: Self.scanPatterns(content, file: entry.filename))
            findings.append(contentsOf: Self.detectSecrets(content, file: entry.filename))
            collectedURLs.append(contentsOf: Self.extractURLs(content.text))
            collectedEmails.append(contentsOf: Self.extractEmails(content.text))
        }

        if !databaseFiles.isEmpty {
            findings.append(AuditFinding(
                ruleID: "database_files", ruleName: "Database Files Present", severity: .warning, confidence: 80,
                description: "SQLite/database files ship in the bundle. Verify they hold no sensitive data.",
                cwe: "CWE-312", owasp: "M2", masvs: "STORAGE-14", category: "storage",
                file: "", line: 0, match: databaseFiles.first ?? "", snippet: databaseFiles.prefix(12).joined(separator: "\n"), occurrences: databaseFiles.count, entropy: nil
            ))
        }
        if !certificateFiles.isEmpty {
            findings.append(AuditFinding(
                ruleID: "certificate_files", ruleName: "Certificates / Profiles in Bundle", severity: .info, confidence: 80,
                description: "Certificate or provisioning files are embedded in the bundle.",
                cwe: "", owasp: "", masvs: "", category: "storage",
                file: "", line: 0, match: certificateFiles.first ?? "", snippet: certificateFiles.prefix(12).joined(separator: "\n"), occurrences: certificateFiles.count, entropy: nil
            ))
        }

        progress("audit_stage_binary", 0.55)
        let executableName = (info["CFBundleExecutable"] as? String) ?? appName
        let binaryPath = appDir + executableName
        guard let rawBinary = zip.data(named: binaryPath) else {
            throw SecurityAuditError.binaryMissing
        }
        var binaryBytes = [UInt8](rawBinary)
        guard let audit = MachOAuditParser.parse(binaryBytes) else {
            throw SecurityAuditError.notAnIPA
        }

        let entitlementsXML = audit.slices.first { $0.entitlementsXML != nil }?.entitlementsXML
        var binaryEntitlements: [String: Any]?
        if let xml = entitlementsXML, let xmlData = xml.data(using: .utf8) {
            binaryEntitlements = Self.plist(xmlData) as? [String: Any]
        }
        if let entitlements = binaryEntitlements {
            profileInfo.entitlementsJSON = Self.jsonString(entitlements)
        }
        let riskEntitlements = binaryEntitlements ?? profileInfo.entitlementsJSON
            .flatMap { $0.data(using: .utf8) }
            .flatMap { Self.plist($0) as? [String: Any] }
        if let entitlements = riskEntitlements {
            findings.append(contentsOf: Self.entitlementRiskFindings(entitlements))
        }

        var masked = binaryBytes
        binaryBytes = []
        for slice in audit.slices {
            if slice.encryption.present, slice.encryption.cryptID != 0 {
                let start = Int(slice.encryption.cryptOffset)
                let end = min(masked.count, start + Int(slice.encryption.cryptSize))
                if start >= 0, start < end {
                    for i in start..<end {
                        masked[i] = 0
                    }
                }
            }
        }

        let binaryStringsText = Self.extractStrings(masked, minLen: 4, maxStrings: 400_000, joinedLimit: 8_000_000)
        let binaryIndex = AuditContentIndex(binaryStringsText)
        masked = []
        progress("audit_stage_strings", 0.72)

        findings.append(contentsOf: Self.scanPatterns(binaryIndex, file: executableName))
        findings.append(contentsOf: Self.detectSecrets(binaryIndex, file: executableName))
        progress("audit_stage_rules", 0.82)

        var trackerText = binaryStringsText
        trackerText += "\n" + audit.slices.flatMap { $0.dylibs }.joined(separator: "\n")
        trackerText += "\n" + frameworkPaths.joined(separator: "\n")
        trackerText += "\n" + allFiles.map(\.filename).joined(separator: "\n")
        let trackers = Self.detectTrackers(trackerText)

        let atsOutput = Self.analyzeATS(atsDict)
        findings.append(contentsOf: atsOutput.findings)

        let checksec = MachOAuditParser.mergedChecksec(audit.slices)
        let first = audit.slices.first
        let binaryInfo = AuditBinaryInfo(
            archs: audit.archs,
            platform: first?.platform,
            minOS: first?.minOS ?? (minOS.isEmpty ? nil : minOS),
            sdk: first?.sdk,
            uuid: first?.uuid,
            binaryType: checksec?.swift == true ? "Swift" : (checksec?.objc == true ? "Objective-C" : "Unknown"),
            dylibs: first?.dylibs ?? [],
            checksec: checksec,
            teamID: first?.codeDirectory?.teamID,
            identifier: first?.codeDirectory?.identifier,
            adhoc: (first?.codeDirectory?.flags ?? 0) & 0x2 != 0,
            entitlementsJSON: binaryEntitlements.flatMap { Self.jsonString($0) }
        )

        progress("audit_stage_score", 0.92)
        let deduped = Self.dedupe(findings)
        let groups = Self.group(deduped)
        let score = Self.computeScore(groups: groups, checksec: checksec)

        let topURLs = Array(NSOrderedSet(array: collectedURLs)).compactMap { $0 as? String }.prefix(200)
        let topEmails = Array(NSOrderedSet(array: collectedEmails)).compactMap { $0 as? String }.prefix(100)

        progress("audit_stage_done", 1.0)
        let attrs = try? FileManager.default.attributesOfItem(atPath: ipaURL.path)
        let ipaSize = (attrs?[.size] as? Int64) ?? 0

        return IPASecurityReport(
            appName: appName,
            bundleID: bundleID,
            version: version,
            minOSVersion: minOS.isEmpty ? first?.minOS : minOS,
            ipaName: ipaURL.lastPathComponent,
            ipaSize: ipaSize,
            score: score,
            binary: binaryInfo,
            checksec: checksec,
            profile: profileInfo,
            ats: atsOutput.summary,
            groups: groups,
            findings: deduped,
            trackers: trackers,
            permissions: permissions,
            urlSchemes: Array(NSOrderedSet(array: urlSchemes)).compactMap { $0 as? String },
            topURLs: Array(topURLs),
            emails: Array(topEmails),
            filesScanned: scanned,
            fileCount: allFiles.count,
            databaseFiles: databaseFiles,
            certificateFiles: certificateFiles,
            entitlementRisks: [],
            date: Date()
        )
    }

    static func appDirectory(in zip: ZipReader) -> String? {
        let payloadEntries = zip.entries.filter { $0.filename.hasPrefix("Payload/") && $0.filename.contains(".app/") }
        guard let first = payloadEntries.first else { return nil }
        guard let range = first.filename.range(of: ".app/") else { return nil }
        return String(first.filename[..<range.upperBound])
    }

    static func appDirComponents(_ appDir: String) -> [String] {
        appDir.split(separator: "/").map(String.init)
    }

    static func plist(_ data: Data) -> Any? {
        try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }

    static func decodeText(_ data: Data) -> String {
        let header = data.prefix(2)
        if header == Data([0xFF, 0xFE]) {
            return String(data: data, encoding: .utf16LittleEndian) ?? String(decoding: data, as: UTF8.self)
        }
        if header == Data([0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16BigEndian) ?? String(decoding: data, as: UTF8.self)
        }
        if data.starts(with: Array("bplist0".utf8)) {
            if let parsed = plist(data) {
                if let json = jsonString(parsed) {
                    return json
                }
                return String(describing: parsed)
            }
        }
        let bytes = [UInt8](data.prefix(8192))
        let zeros = bytes.filter { $0 == 0 }.count
        if zeros > bytes.count / 8 {
            let evenZeros = bytes.enumerated().filter { $0.offset % 2 == 0 && $0.element == 0 }.count
            if evenZeros >= zeros - evenZeros {
                return String(data: data, encoding: .utf16LittleEndian) ?? String(decoding: data, as: UTF8.self)
            }
            return String(data: data, encoding: .utf16BigEndian) ?? String(decoding: data, as: UTF8.self)
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func readProfile(zip: ZipReader, appDir: String) -> AuditProfileInfo {
        let path = appDir + "embedded.mobileprovision"
        guard let data = zip.data(named: path) else {
            return emptyProfile()
        }
        guard let plistData = Self.plistData(inCMS: data),
              let plist = Self.plist(plistData) as? [String: Any] else {
            return AuditProfileInfo(present: true, name: nil, teamName: nil, teamIdentifiers: [], created: nil, expires: nil, provisionedDevices: nil, distribution: "unknown", certificateCount: 0, entitlementsJSON: nil)
        }
        let name = plist["Name"] as? String
        let teamName = (plist["TeamName"] as? String) ?? ""
        let teamIDs = (plist["TeamIdentifier"] as? [String]) ?? []
        let created = plist["CreationDate"] as? Date
        let expires = plist["ExpirationDate"] as? Date
        let devices = plist["ProvisionedDevices"] as? [String]
        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        let enterprise = plist["ProvisionsAllDevices"] != nil
        let getTaskAllow = (entitlements["get-task-allow"] as? Bool) ?? (plist["get-task-allow"] as? Bool) ?? false
        var certs = 1
        if let certArray = plist["developerCertificates"] as? [Any] {
            certs = max(1, certArray.count)
        }
        let distribution: String
        if enterprise {
            distribution = "enterprise"
        } else if getTaskAllow {
            distribution = "development"
        } else if devices != nil {
            distribution = "ad-hoc"
        } else {
            distribution = "app-store"
        }
        return AuditProfileInfo(
            present: true,
            name: name,
            teamName: teamName.isEmpty ? nil : teamName,
            teamIdentifiers: teamIDs,
            created: created,
            expires: expires,
            provisionedDevices: devices?.count,
            distribution: distribution,
            certificateCount: certs,
            entitlementsJSON: entitlements.isEmpty ? nil : Self.jsonString(entitlements)
        )
    }

    static func emptyProfile() -> AuditProfileInfo {
        AuditProfileInfo(present: false, name: nil, teamName: nil, teamIdentifiers: [], created: nil, expires: nil, provisionedDevices: nil, distribution: "unknown", certificateCount: 0, entitlementsJSON: nil)
    }

    static func plistData(inCMS data: Data) -> Data? {
        let bytes = [UInt8](data)
        let openTag = Array("<?xml".utf8)
        let closeTag = Array("</plist>".utf8)
        guard var start = Self.indexOf(bytes, needle: openTag, from: 0) else { return nil }
        var end = -1
        var searchFrom = start
        while let candidate = Self.indexOf(bytes, needle: closeTag, from: searchFrom) {
            end = candidate + closeTag.count
            searchFrom = candidate + 1
        }
        guard end > start else { return nil }
        return Data(bytes[start..<end])
    }

    static func indexOf(_ bytes: [UInt8], needle: [UInt8], from: Int) -> Int? {
        guard !needle.isEmpty, bytes.count >= needle.count else { return nil }
        var i = from
        let limit = bytes.count - needle.count
        while i <= limit {
            if bytes[i] == needle[0] {
                var j = 1
                while j < needle.count, bytes[i + j] == needle[j] {
                    j += 1
                }
                if j == needle.count {
                    return i
                }
            }
            i += 1
        }
        return nil
    }

    static func scanPatterns(_ content: AuditContentIndex, file: String) -> [AuditFinding] {
        var out: [AuditFinding] = []
        for rule in AuditRuleBook.rules {
            for regex in rule.regexes {
                var count = 0
                regex.enumerateMatches(in: content.text, options: [], range: NSRange(location: 0, length: content.limit)) { match, _, _ in
                    guard let match else { return }
                    count += 1
                    if count > 200 { return }
                    out.append(AuditFinding(
                        ruleID: rule.id,
                        ruleName: rule.name,
                        severity: rule.severity,
                        confidence: rule.confidence,
                        description: rule.description,
                        cwe: rule.cwe,
                        owasp: rule.owasp,
                        masvs: rule.masvs,
                        category: rule.category,
                        file: file,
                        line: content.lineNumber(at: match.range.location),
                        match: String(content.nsText.substring(with: match.range).prefix(200)),
                        snippet: content.snippet(index: match.range.location),
                        occurrences: 1,
                        entropy: nil
                    ))
                }
            }
        }
        return out
    }

    static func detectSecrets(_ content: AuditContentIndex, file: String) -> [AuditFinding] {
        var out: [AuditFinding] = []
        for detector in AuditRuleBook.secretDetectors {
            detector.regex.enumerateMatches(in: content.text, options: [], range: NSRange(location: 0, length: content.limit)) { match, _, stop in
                guard let match else { return }
                let nsContent = content.nsText
                let contextStart = max(0, match.range.location - 64)
                let contextEnd = min(nsContent.length, match.range.location + match.range.length + 64)
                let context = nsContent.substring(with: NSRange(location: contextStart, length: contextEnd - contextStart))
                let value = match.numberOfRanges > detector.captureGroup && detector.captureGroup > 0
                    ? nsContent.substring(with: match.range(at: detector.captureGroup))
                    : nsContent.substring(with: match.range)
                var accepted = true
                switch detector.gate {
                case .none:
                    accepted = true
                case .awsSecretContext:
                    accepted = context.range(of: "aws[_-]?secret|secret[_-]?access[_-]?key", options: [.regularExpression, .caseInsensitive]) != nil && AuditEntropy.shannonEntropy(value) >= 4.5
                case .twilioTokenContext:
                    accepted = context.range(of: "twilio.{0,20}(auth|token)", options: [.regularExpression, .caseInsensitive]) != nil
                case .assignedHighEntropy:
                    accepted = AuditEntropy.isHighEntropySecret(value, minEntropy: 4.0, minBase64Entropy: 4.3)
                }
                if !accepted {
                    return
                }
                let entropy = AuditEntropy.shannonEntropy(value)
                out.append(AuditFinding(
                    ruleID: detector.id,
                    ruleName: detector.name,
                    severity: detector.severity,
                    confidence: detector.confidence,
                    description: detector.description,
                    cwe: detector.cwe,
                    owasp: detector.owasp,
                    masvs: detector.masvs,
                    category: "secret",
                    file: file,
                    line: content.lineNumber(at: match.range.location),
                    match: String(nsContent.substring(with: match.range).prefix(200)),
                    snippet: content.snippet(index: match.range.location),
                    occurrences: 1,
                    entropy: (entropy * 100).rounded() / 100
                ))
                if out.count > 1500 {
                    stop.pointee = true
                }
            }
        }
        return out
    }

    static func detectTrackers(_ text: String) -> [AuditTracker] {
        var out: [AuditTracker] = []
        var seen = Set<String>()
        for tracker in AuditRuleBook.trackers {
            if seen.contains(tracker.name) { continue }
            for regex in tracker.regexes {
                if regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: min((text as NSString).length, 4_000_000))) != nil {
                    out.append(AuditTracker(name: tracker.name, category: tracker.category, matchedPattern: regex.pattern))
                    seen.insert(tracker.name)
                    break
                }
            }
        }
        return out
    }

    static func extractURLs(_ content: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: "https?://[^\\s\"'<>)\\]]+", options: [.caseInsensitive])
        return matches(regex, in: content)
    }

    static func extractEmails(_ content: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")
        return matches(regex, in: content)
    }

    private static func matches(_ regex: NSRegularExpression, in content: String) -> [String] {
        let nsContent = content as NSString
        let results = regex.matches(in: content, options: [], range: NSRange(location: 0, length: min(nsContent.length, 4_000_000)))
        return results.prefix(2000).map { nsContent.substring(with: $0.range) }
    }

    static func extractStrings(_ bytes: [UInt8], minLen: Int, maxStrings: Int, joinedLimit: Int) -> String {
        var strings: [String] = []
        strings.reserveCapacity(4096)
        var current: [UInt8] = []
        current.reserveCapacity(64)
        var total = 0
        for b in bytes {
            if b >= 32, b <= 126 {
                current.append(b)
            } else {
                if current.count >= minLen {
                    strings.append(String(decoding: current, as: UTF8.self))
                    total += current.count + 1
                    if strings.count >= maxStrings || total >= joinedLimit {
                        break
                    }
                }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= minLen, strings.count < maxStrings {
            strings.append(String(decoding: current, as: UTF8.self))
        }
        return strings.joined(separator: "\n")
    }

    static func analyzeATS(_ dict: [String: Any]) -> ATSRuleOutput {
        var findings: [AuditFinding] = []
        let arbitrary = (dict["NSAllowsArbitraryLoads"] as? Bool) ?? false
        let localNetworking = (dict["NSAllowsLocalNetworking"] as? Bool) ?? false
        let webContent = (dict["NSAllowsArbitraryLoadsInWebContent"] as? Bool) ?? false
        let domains = dict["NSExceptionDomains"] as? [String: Any] ?? [:]

        var rows: [ATSDomainRow] = []
        for (domain, rawConfig) in domains.sorted(by: { $0.key < $1.key }) {
            guard let config = rawConfig as? [String: Any] else { continue }
            let insecure = (config["NSExceptionAllowsInsecureHTTPLoads"] as? Bool) ?? (config["NSExceptionAllowsInsecureHTTPLoads"] as? NSNumber)?.boolValue ?? false
            let minTLS = (config["NSExceptionMinimumTLSVersion"] as? String) ?? nil
            let forwardSecrecy = (config["NSExceptionRequiresForwardSecrecy"] as? Bool) ?? true
            let pinnedLeaf = config["NSPinnedLeafIdentities"] != nil
            let pinnedCA = config["NSPinnedDomains"] != nil || config["NSPinnedCAIdentities"] != nil
            var issues: [String] = []
            if insecure {
                issues.append("no-http-block")
                findings.append(AuditFinding(
                    ruleID: "ats_exception_http", ruleName: "ATS Exception: Insecure HTTP for \(domain)", severity: .high, confidence: 100,
                    description: "Domain \"\(domain)\" allows insecure HTTP connections.",
                    cwe: "CWE-319", owasp: "M3", masvs: "NETWORK-1", category: "network",
                    file: "Info.plist", line: 0, match: "\(domain): NSExceptionAllowsInsecureHTTPLoads = true", snippet: "", occurrences: 1, entropy: nil
                ))
            }
            if let minTLS, tlsRank(minTLS) < tlsRank("TLSv1.2") {
                issues.append("weak-tls")
                findings.append(AuditFinding(
                    ruleID: "ats_weak_tls", ruleName: "ATS: Weak TLS for \(domain)", severity: .warning, confidence: 90,
                    description: "Domain \"\(domain)\" permits \(minTLS) (deprecated).",
                    cwe: "CWE-327", owasp: "M5", masvs: "NETWORK-2", category: "network",
                    file: "Info.plist", line: 0, match: "\(domain): \(minTLS)", snippet: "", occurrences: 1, entropy: nil
                ))
            }
            if !forwardSecrecy, !insecure {
                issues.append("no-pfs")
                findings.append(AuditFinding(
                    ruleID: "ats_no_pfs", ruleName: "ATS: PFS Disabled for \(domain)", severity: .warning, confidence: 90,
                    description: "Domain \"\(domain)\" disables Forward Secrecy (NSExceptionRequiresForwardSecrecy = false).",
                    cwe: "", owasp: "", masvs: "NETWORK-3", category: "network",
                    file: "Info.plist", line: 0, match: "\(domain): NSExceptionRequiresForwardSecrecy = false", snippet: "", occurrences: 1, entropy: nil
                ))
            }
            if pinnedLeaf || pinnedCA {
                findings.append(AuditFinding(
                    ruleID: "ats_pinning", ruleName: "ATS: Pinned Certs for \(domain)", severity: .secure, confidence: 95,
                    description: "Domain \"\(domain)\" pins certificates - strong configuration.",
                    cwe: "", owasp: "", masvs: "NETWORK-4", category: "network",
                    file: "Info.plist", line: 0, match: domain, snippet: "", occurrences: 1, entropy: nil
                ))
            }
            rows.append(ATSDomainRow(
                domain: domain,
                includesSubdomains: (config["NSIncludesSubdomains"] as? Bool) ?? false,
                allowsInsecureHTTP: insecure,
                minimumTLSVersion: minTLS,
                requiresForwardSecrecy: forwardSecrecy,
                pinnedIdentities: pinnedLeaf ? 1 : (pinnedCA ? 2 : 0),
                issues: issues
            ))
        }

        if arbitrary {
            findings.append(AuditFinding(
                ruleID: "ats_arbitrary_loads", ruleName: "ATS Globally Disabled", severity: .high, confidence: 100,
                description: "NSAllowsArbitraryLoads disables ATS globally - every domain may use plain HTTP and weak TLS.",
                cwe: "CWE-319", owasp: "M3", masvs: "NETWORK-1", category: "network",
                file: "Info.plist", line: 0, match: "NSAllowsArbitraryLoads = true", snippet: "", occurrences: 1, entropy: nil
            ))
        }

        let verdict: String
        if arbitrary, rows.isEmpty {
            verdict = "globally-disabled"
        } else if arbitrary || rows.contains(where: { !$0.issues.isEmpty }) {
            verdict = rows.allSatisfy { !$0.issues.isEmpty } ? "mixed" : "mixed"
        } else if !rows.isEmpty {
            verdict = "strict-with-exceptions"
        } else {
            verdict = "strict"
        }
        let summary = ATSSummary(allowsArbitraryLoads: arbitrary, allowsLocalNetworking: localNetworking, allowsAnyLoadsCloud: webContent, verdict: verdict, domains: rows)
        return ATSRuleOutput(summary: summary, findings: findings)
    }

    static func tlsRank(_ v: String) -> Int {
        switch v.lowercased() {
        case "ktlsprotocol1", "tlsv1.0", "tlsv1", "tls1": return 10
        case "ktlsprotocol11", "tlsv1.1", "tls11": return 11
        case "ktlsprotocol12", "tlsv1.2", "tls12": return 12
        case "ktlsprotocol13", "tlsv1.3", "tls13": return 13
        default: return 0
        }
    }

    static func entitlementRiskFindings(_ entitlements: [String: Any]) -> [AuditFinding] {
        var findings: [AuditFinding] = []
        func add(_ ruleID: String, _ name: String, _ severity: AuditSeverity, _ description: String, _ match: String) {
            findings.append(AuditFinding(
                ruleID: ruleID, ruleName: name, severity: severity, confidence: 100,
                description: description, cwe: "", owasp: "", masvs: "", category: "entitlements",
                file: "entitlements", line: 0, match: match, snippet: "", occurrences: 1, entropy: nil
            ))
        }
        if (entitlements["get-task-allow"] as? Bool) == true {
            add("ent_get_task_allow", "Debuggable Binary (get-task-allow)", .high, "get-task-allow = true allows a debugger to attach. Expected for development profiles; unacceptable for store builds.", "get-task-allow = true")
        }
        if let appID = (entitlements["application-identifier"] as? String), appID.contains("*") {
            add("ent_wildcard", "Wildcard Application Identifier", .warning, "The App ID is a wildcard (\(appID)); the binary is not bound to a single App Store identity.", appID)
        }
        let networkExtensionKeys = entitlements.keys.filter { $0.hasPrefix("com.apple.developer.network.networkextension") }
        if !networkExtensionKeys.isEmpty {
            add("ent_network_extension", "Network Extension Entitlement", .warning, "Network extension entitlement present - packet tunnel / content filter capability.", networkExtensionKeys.joined(separator: ", "))
        }
        if entitlements["com.apple.developer.networking.vpn.api"] != nil {
            add("ent_vpn", "VPN Entitlement", .warning, "VPN configuration entitlement present.", "com.apple.developer.networking.vpn.api")
        }
        if let keychain = entitlements["keychain-access-groups"] as? [Any], !keychain.isEmpty {
            add("ent_keychain", "Keychain Access Groups", .info, "\(keychain.count) keychain access group(s) declared.", keychain.compactMap { $0 as? String }.joined(separator: ", "))
        }
        if let icloud = entitlements["com.apple.developer.icloud-containers"] as? [Any], !icloud.isEmpty {
            add("ent_icloud", "iCloud Containers", .info, "\(icloud.count) iCloud container(s) declared.", "")
        }
        if entitlements["aps-environment"] != nil {
            add("ent_aps", "Push Notifications", .info, "APNs environment declared (\(entitlements["aps-environment"] ?? "")).", "aps-environment")
        }
        if let domains = entitlements["com.apple.developer.associated-domains"] as? [Any], !domains.isEmpty {
            add("ent_associated_domains", "Associated Domains", .info, "\(domains.count) associated domain(s) declared.", "")
        }
        return findings
    }

    static func dedupe(_ findings: [AuditFinding]) -> [AuditFinding] {
        var map: [String: AuditFinding] = [:]
        for f in findings {
            if var existing = map[f.id] {
                existing.occurrences += 1
                map[f.id] = existing
            } else {
                map[f.id] = f
            }
        }
        return Array(map.values).sorted { lhs, rhs in
            if lhs.severity.rank != rhs.severity.rank {
                return lhs.severity.rank > rhs.severity.rank
            }
            if lhs.confidence != rhs.confidence {
                return lhs.confidence > rhs.confidence
            }
            return lhs.ruleName < rhs.ruleName
        }
    }

    static func group(_ findings: [AuditFinding]) -> [AuditGroup] {
        var order: [String] = []
        var byRule: [String: [AuditFinding]] = [:]
        for f in findings {
            if byRule[f.ruleID] == nil {
                order.append(f.ruleID)
            }
            byRule[f.ruleID, default: []].append(f)
        }
        return order.map { ruleID in
            let instances = byRule[ruleID] ?? []
            let first = instances.first!
            let avg = instances.map(\.confidence).reduce(0, +) / max(1, instances.count)
            return AuditGroup(
                ruleID: ruleID,
                ruleName: first.ruleName,
                severity: instances.map(\.severity).max() ?? .info,
                description: first.description,
                cwe: first.cwe,
                owasp: first.owasp,
                masvs: first.masvs,
                category: first.category,
                avgConfidence: avg,
                instances: instances
            )
        }
    }

    static func computeScore(groups: [AuditGroup], checksec: AuditChecksec?) -> Int {
        var score = 100.0
        let weights: [AuditSeverity: Double] = [.high: 10, .warning: 3, .info: 0.3, .secure: -2]
        var penalty = 0.0
        var bonus = 0.0
        for group in groups {
            guard let w = weights[group.severity], w != 0 else { continue }
            let conf = Double(group.avgConfidence) / 100
            let n = max(1, group.instances.count)
            let mult = min(3, 1 + log10(Double(n)))
            let delta = w * conf * mult
            if delta >= 0 {
                penalty += delta
            } else {
                bonus += -delta
            }
        }
        penalty = min(penalty, 80)
        bonus = min(bonus, 15)
        score -= penalty
        score += bonus
        if let cs = checksec {
            score += cs.pie ? 2 : -6
            score += cs.stackCanary ? 1 : -3
            score += cs.codeSigned ? 1 : -5
            if cs.allowsStackExec {
                score -= 4
            }
        }
        return max(0, min(100, Int(score.rounded())))
    }

    static func jsonString(_ value: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(value) else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

struct AuditContentIndex {
    let text: String
    let nsText: NSString
    let limit: Int
    let lines: [String]
    private let lineStarts: [Int]

    init(_ text: String) {
        self.text = text
        self.nsText = text as NSString
        self.limit = min(nsText.length, 4_000_000)
        self.lines = text.components(separatedBy: "\n")
        var starts: [Int] = [0]
        var offset = 0
        for ch in text {
            offset += 1
            if ch == "\n" {
                starts.append(offset)
            }
        }
        self.lineStarts = starts
    }

    func lineNumber(at index: Int) -> Int {
        var lo = 0
        var hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= index {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        return lo + 1
    }

    func snippet(index: Int) -> String {
        let line = lineNumber(at: index)
        let startLine = max(0, line - 3)
        let endLine = min(lines.count, line + 2)
        var out: [String] = []
        for i in startLine..<endLine {
            let marker = (i + 1 == line) ? ">>>" : "   "
            out.append("\(marker) \(i + 1): \(lines[i])")
        }
        return out.joined(separator: "\n")
    }
}
