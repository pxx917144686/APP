import ZsignSwift
import Foundation
import Security
import CryptoKit
import X509

struct SigningCertificate: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var displayName: String
    var originalFileName: String
    var fileName: String
    var commonName: String
    var teamID: String
    var expiresAt: Date?
    var serialNumber: String?
    var fingerprint: String?
    var issuer: String?
    var subject: String?
    var notBefore: Date?
    var importedAt: Date
    var country: String? = nil
    var organization: String? = nil
    var organizationalUnit: String? = nil
    var userID: String? = nil
}

struct ProfileCertificate: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var commonName: String
    var teamID: String
    var serialNumber: String?
    var fingerprint: String?
    var issuer: String?
    var subject: String
    var notBefore: Date?
    var notAfter: Date?
}

struct SigningProfile: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var displayName: String
    var originalFileName: String
    var fileName: String
    var applicationIdentifier: String
    var bundleIDPattern: String
    var teamID: String
    var teamName: String
    var expiresAt: Date?
    var deviceCount: Int
    var isEnterprise: Bool
    var provisionsAllDevices: Bool?
    var provisionedDevices: [String]?
    var platforms: [String]
    var certificates: [ProfileCertificate]?
    var entitlementsData: Data?
    var entitlementKeys: [String]?
    var entitlementDescriptions: [String: String]?
    var importedAt: Date
    var profileUUID: String? = nil
    var creationDate: Date? = nil

    var isWildcard: Bool { bundleIDPattern.contains("*") }

    func covers(bundleID: String) -> Bool {
        let pattern = bundleIDPattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty else { return false }
        if pattern == "*" { return true }
        if pattern.hasSuffix("*") {
            return bundleID.hasPrefix(String(pattern.dropLast()))
        }
        return pattern == bundleID
    }
}

enum SigningStoreError: LocalizedError {
    case badPassword
    case invalidCertificate
    case invalidProfile
    case emptyFile
    case fileWriteFailed

    var errorDescription: String? {
        switch self {
        case .badPassword: return "sign_err_bad_password".localized
        case .invalidCertificate: return "sign_err_invalid_cert".localized
        case .invalidProfile: return "sign_err_invalid_profile".localized
        case .emptyFile: return "sign_err_empty_file".localized
        case .fileWriteFailed: return "sign_err_write_failed".localized
        }
    }
}

private enum SigningKeychain {
    private static let store = KeychainService.signing

    static func set(_ password: String, account: String) -> Bool {
        store.set(password, for: account)
    }

    static func password(account: String) -> String? {
        store.string(for: account)
    }

    static func delete(account: String) {
        store.remove(account)
    }
}

@MainActor
final class SigningStore: ObservableObject {
    static let shared = SigningStore()

    @Published private(set) var certificates: [SigningCertificate] = []
    @Published private(set) var profiles: [SigningProfile] = []
    @Published var selectedCertificateID: UUID?
    @Published var selectedProfileID: UUID?

    private let documentsDirectory: URL
    private let rootURL: URL
    private let certificatesDirectory: URL
    private let profilesDirectory: URL
    private let secretsDirectory: URL
    let importedIPADirectory: URL
    let injectionDirectory: URL
    let signedOutputDirectory: URL

    private let selectedCertificateKey = "signing_selected_certificate"
    private let selectedProfileKey = "signing_selected_profile"
    private var loadGeneration = 0

    private init() {
        documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        rootURL = documentsDirectory.appendingPathComponent("Signing", isDirectory: true)
        certificatesDirectory = rootURL.appendingPathComponent("Certificates", isDirectory: true)
        profilesDirectory = rootURL.appendingPathComponent("Profiles", isDirectory: true)
        secretsDirectory = applicationSupport
            .appendingPathComponent("Signing", isDirectory: true)
            .appendingPathComponent("Secrets", isDirectory: true)
        importedIPADirectory = rootURL.appendingPathComponent("IPAs", isDirectory: true)
        injectionDirectory = rootURL.appendingPathComponent("Injections", isDirectory: true)
        signedOutputDirectory = rootURL.appendingPathComponent("Signed", isDirectory: true)

        Task.detached(priority: .userInitiated) { [weak self] in
            await self?.prepareStorageAndLoad()
        }
    }

    nonisolated private func prepareStorageAndLoad() async {
        for directory in [rootURL, certificatesDirectory, profilesDirectory, secretsDirectory, importedIPADirectory, injectionDirectory, signedOutputDirectory] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let legacySecrets = documentsDirectory.appendingPathComponent("Signing/Secrets", isDirectory: true)
        if let items = try? FileManager.default.contentsOfDirectory(at: legacySecrets, includingPropertiesForKeys: nil) {
            for item in items {
                let target = secretsDirectory.appendingPathComponent(item.lastPathComponent)
                if FileManager.default.fileExists(atPath: target.path) {
                    try? FileManager.default.removeItem(at: item)
                } else {
                    try? FileManager.default.moveItem(at: item, to: target)
                }
                try? FileManager.default.setAttributes([FileAttributeKey(rawValue: "NSFileProtection"): FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path)
            }
            try? FileManager.default.removeItem(at: legacySecrets)
        }

        await load()
    }

    var selectedCertificate: SigningCertificate? {
        certificates.first(where: { $0.id == selectedCertificateID })
    }

    var selectedProfile: SigningProfile? {
        profiles.first(where: { $0.id == selectedProfileID })
    }

    nonisolated func certificateURL(for certificate: SigningCertificate) -> URL {
        certificatesDirectory.appendingPathComponent(certificate.fileName)
    }

    func profileURL(for profile: SigningProfile) -> URL {
        profilesDirectory.appendingPathComponent(profile.fileName)
    }

    nonisolated func password(for certificate: SigningCertificate) -> String? {
        if let value = SigningKeychain.password(account: certificate.id.uuidString) {
            return value
        }
        let fallback = secretsDirectory.appendingPathComponent("\(certificate.id.uuidString).txt")
        return try? String(contentsOf: fallback, encoding: .utf8)
    }

    func importCertificate(data: Data, originalFileName: String, password: String, displayName: String) throws -> SigningCertificate {
        loadGeneration += 1
        guard !data.isEmpty else { throw SigningStoreError.emptyFile }
        let metadata: SigningParser.CertificateMetadata
        do {
            metadata = try SigningParser.certificate(data: data, password: password)
        } catch {
            throw error
        }
        let fallbackName = (originalFileName as NSString).deletingPathExtension
        let resolvedCommonName = metadata.commonName.isEmpty ? fallbackName : metadata.commonName
        let id = UUID()
        let fileName = "\(id.uuidString).p12"
        let destination = certificatesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            throw SigningStoreError.fileWriteFailed
        }

        let certificate = SigningCertificate(
            id: id,
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? resolvedCommonName : displayName,
            originalFileName: originalFileName,
            fileName: fileName,
            commonName: resolvedCommonName,
            teamID: metadata.teamID,
            expiresAt: metadata.expiresAt,
            serialNumber: metadata.serialNumber,
            fingerprint: metadata.fingerprint,
            issuer: metadata.issuer,
            subject: metadata.subject,
            notBefore: metadata.notBefore,
            importedAt: Date(),
            country: metadata.country,
            organization: metadata.organization,
            organizationalUnit: metadata.organizationalUnit,
            userID: metadata.userID
        )
        if !SigningKeychain.set(password, account: id.uuidString) {
            let fallback = secretsDirectory.appendingPathComponent("\(id.uuidString).txt")
            try? password.write(to: fallback, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([FileAttributeKey(rawValue: "NSFileProtection"): FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: fallback.path)
        }
        certificates.append(certificate)
        selectedCertificateID = id
        pairProfileToCertificate()
        save()
        return certificate
    }

    func importProfile(data: Data, originalFileName: String) throws -> SigningProfile {
        loadGeneration += 1
        guard !data.isEmpty else { throw SigningStoreError.emptyFile }
        let metadata = try SigningParser.profile(data: data)
        let id = UUID()
        let fileName = "\(id.uuidString).mobileprovision"
        let destination = profilesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            throw SigningStoreError.fileWriteFailed
        }

        let profile = SigningProfile(
            id: id,
            displayName: metadata.name,
            originalFileName: originalFileName,
            fileName: fileName,
            applicationIdentifier: metadata.applicationIdentifier,
            bundleIDPattern: metadata.bundleIDPattern,
            teamID: metadata.teamID,
            teamName: metadata.teamName,
            expiresAt: metadata.expiresAt,
            deviceCount: metadata.deviceCount,
            isEnterprise: metadata.isEnterprise,
            provisionsAllDevices: metadata.provisionsAllDevices,
            provisionedDevices: metadata.provisionedDevices,
            platforms: metadata.platforms,
            certificates: metadata.certificates,
            entitlementsData: metadata.entitlementsData,
            entitlementKeys: metadata.entitlementKeys,
            entitlementDescriptions: metadata.entitlementDescriptions,
            importedAt: Date(),
            profileUUID: metadata.uuid,
            creationDate: metadata.creationDate
        )
        profiles.append(profile)
        selectedProfileID = id
        pairCertificateToProfile()
        save()
        return profile
    }

    func importIPABackground(from source: URL) async throws -> URL {
        let fileName = source.lastPathComponent.isEmpty ? UUID().uuidString + ".ipa" : source.lastPathComponent
        let destination = importedIPADirectory.appendingPathComponent("\(UUID().uuidString)-\(fileName)")
        let needsScope = source.startAccessingSecurityScopedResource()
        return try await Task.detached(priority: .utility) {
            defer { if needsScope { source.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.copyItem(at: source, to: destination)
                return destination
            } catch {
                throw SigningStoreError.fileWriteFailed
            }
        }.value
    }

    func importIPA(from source: URL) throws -> URL {
        let fileName = source.lastPathComponent.isEmpty ? UUID().uuidString + ".ipa" : source.lastPathComponent
        let destination = importedIPADirectory.appendingPathComponent("\(UUID().uuidString)-\(fileName)")
        let needsScope = source.startAccessingSecurityScopedResource()
        defer { if needsScope { source.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            throw SigningStoreError.fileWriteFailed
        }
        return destination
    }

    func bestProfile(for bundleID: String, certificate: SigningCertificate?) -> SigningProfile? {
        let now = Date()
        let candidates = profiles.filter { profile in
            guard profile.expiresAt == nil || profile.expiresAt! > now else { return false }
            guard profile.covers(bundleID: bundleID) else { return false }
            if let certificate, !certificate.teamID.isEmpty, !profile.teamID.isEmpty,
               certificate.teamID != profile.teamID {
                return false
            }
            if let certificate,
               let certificates = profile.certificates,
               !certificates.isEmpty,
               let rawFingerprint = certificate.fingerprint,
               !rawFingerprint.isEmpty {
                let fingerprint = rawFingerprint.replacingOccurrences(of: ":", with: "").uppercased()
                let profileFingerprints = certificates.compactMap { $0.fingerprint?.replacingOccurrences(of: ":", with: "").uppercased() }
                if !profileFingerprints.isEmpty, !profileFingerprints.contains(fingerprint) {
                    return false
                }
            }
            return true
        }
        return candidates.sorted { lhs, rhs in
            let lhsExact = lhs.bundleIDPattern == bundleID
            let rhsExact = rhs.bundleIDPattern == bundleID
            if lhsExact != rhsExact { return lhsExact }
            return (lhs.expiresAt ?? .distantFuture) > (rhs.expiresAt ?? .distantFuture)
        }.first
    }

    @discardableResult
    func selectBestProfile(for bundleID: String, certificate: SigningCertificate?) -> SigningProfile? {
        guard let best = bestProfile(for: bundleID, certificate: certificate) else { return nil }
        selectedProfileID = best.id
        if let certificate {
            selectedCertificateID = certificate.id
        } else if let match = certificates.first(where: { $0.teamID == best.teamID }) {
            selectedCertificateID = match.id
        }
        save()
        return best
    }

    func selectCertificate(_ id: UUID?) {
        selectedCertificateID = id
        pairProfileToCertificate()
        save()
    }

    func selectProfile(_ id: UUID?) {
        selectedProfileID = id
        pairCertificateToProfile()
        save()
    }

    private func pairProfileToCertificate() {
        guard let certificate = selectedCertificate else { return }
        if let profile = selectedProfile,
           !certificate.teamID.isEmpty,
           !profile.teamID.isEmpty,
           certificate.teamID == profile.teamID {
            return
        }
        guard !certificate.teamID.isEmpty else { return }
        if let match = profiles.first(where: { $0.teamID == certificate.teamID }) {
            selectedProfileID = match.id
        }
    }

    private func pairCertificateToProfile() {
        guard let profile = selectedProfile else { return }
        if let certificate = selectedCertificate,
           !certificate.teamID.isEmpty,
           certificate.teamID == profile.teamID {
            return
        }
        guard !profile.teamID.isEmpty else { return }
        if let match = certificates.first(where: { $0.teamID == profile.teamID }) {
            selectedCertificateID = match.id
        }
    }

    func importInjection(from source: URL, isFramework: Bool) throws -> URL {
        let destination = injectionDirectory.appendingPathComponent("\(UUID().uuidString)-\(source.lastPathComponent)")
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            throw SigningStoreError.fileWriteFailed
        }
        return destination
    }

    func deleteCertificate(_ certificate: SigningCertificate) {
        loadGeneration += 1
        try? FileManager.default.removeItem(at: certificateURL(for: certificate))
        SigningKeychain.delete(account: certificate.id.uuidString)
        try? FileManager.default.removeItem(at: secretsDirectory.appendingPathComponent("\(certificate.id.uuidString).txt"))
        certificates.removeAll { $0.id == certificate.id }
        if selectedCertificateID == certificate.id {
            selectedCertificateID = certificates.first?.id
        }
        save()
    }

    func deleteProfile(_ profile: SigningProfile) {
        loadGeneration += 1
        try? FileManager.default.removeItem(at: profileURL(for: profile))
        profiles.removeAll { $0.id == profile.id }
        if selectedProfileID == profile.id {
            selectedProfileID = profiles.first?.id
        }
        save()
    }

    func newSignedOutputURL(for source: URL) -> URL {
        let stem = source.deletingPathExtension().lastPathComponent
        let base = signedOutputDirectory.appendingPathComponent("\(stem)-signed.ipa")
        if !FileManager.default.fileExists(atPath: base.path) { return base }
        let stamp = Int(Date().timeIntervalSince1970)
        return signedOutputDirectory.appendingPathComponent("\(stem)-signed-\(stamp).ipa")
    }

    private struct LoadedSigningState {
        var certificates: [SigningCertificate] = []
        var profiles: [SigningProfile] = []
        var selectedCertificateID: UUID?
        var selectedProfileID: UUID?
        var needsSave = false
    }

    private func load() {
        loadGeneration += 1
        let generation = loadGeneration
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let state = self.computeLoadedState()
            await MainActor.run {
                guard self.loadGeneration == generation else { return }
                self.applyLoadedState(state)
            }
        }
    }

    nonisolated private func computeLoadedState() -> LoadedSigningState {
        var state = LoadedSigningState()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if SigningDatabase.isEmpty(collection: "certificates"),
           let legacy = SigningDatabase.legacyJSON(named: "certificates.json", in: rootURL),
           let decoded = try? decoder.decode([SigningCertificate].self, from: legacy) {
            state.certificates = decoded
            SigningDatabase.save(
                decoded,
                collection: "certificates",
                key: { $0.id.uuidString },
                sort: { $0.importedAt.timeIntervalSinceReferenceDate }
            )
            SigningDatabase.markMigrated(filename: "certificates.json", in: rootURL)
        } else if let decoded = SigningDatabase.load(SigningCertificate.self, collection: "certificates") {
            state.certificates = decoded
        }
        state.certificates = state.certificates.filter {
            FileManager.default.fileExists(atPath: certificatesDirectory.appendingPathComponent($0.fileName).path)
        }

        if SigningDatabase.isEmpty(collection: "profiles"),
           let legacy = SigningDatabase.legacyJSON(named: "profiles.json", in: rootURL),
           let decoded = try? decoder.decode([SigningProfile].self, from: legacy) {
            state.profiles = decoded
            SigningDatabase.save(
                decoded,
                collection: "profiles",
                key: { $0.id.uuidString },
                sort: { $0.importedAt.timeIntervalSinceReferenceDate }
            )
            SigningDatabase.markMigrated(filename: "profiles.json", in: rootURL)
        } else if let decoded = SigningDatabase.load(SigningProfile.self, collection: "profiles") {
            state.profiles = decoded
        }
        state.profiles = state.profiles.filter {
            FileManager.default.fileExists(atPath: profilesDirectory.appendingPathComponent($0.fileName).path)
        }

        var enriched = false
        var reparseFailed = false
        let parseVersionKey = "signing_profile_parse_version"
        let parseVersion = 2
        let storedVersion = UserDefaults.standard.integer(forKey: parseVersionKey)
        let needsFullReparse = storedVersion < parseVersion
        for index in state.profiles.indices {
            let item = state.profiles[index]
            guard needsFullReparse
                || item.certificates == nil
                || item.entitlementsData == nil
                || item.entitlementKeys == nil
                || item.provisionedDevices == nil else { continue }
            guard let data = try? Data(contentsOf: profilesDirectory.appendingPathComponent(item.fileName)),
                  let metadata = try? SigningParser.profile(data: data) else {
                reparseFailed = true
                continue
            }
            var updated = item
            updated.applicationIdentifier = metadata.applicationIdentifier
            updated.bundleIDPattern = metadata.bundleIDPattern
            updated.teamID = metadata.teamID
            updated.teamName = metadata.teamName
            updated.expiresAt = metadata.expiresAt
            updated.deviceCount = metadata.deviceCount
            updated.isEnterprise = metadata.isEnterprise
            updated.provisionsAllDevices = metadata.provisionsAllDevices
            updated.provisionedDevices = metadata.provisionedDevices
            updated.platforms = metadata.platforms
            updated.certificates = metadata.certificates
            updated.entitlementsData = metadata.entitlementsData
            updated.entitlementKeys = metadata.entitlementKeys
            updated.entitlementDescriptions = metadata.entitlementDescriptions
            updated.profileUUID = metadata.uuid
            updated.creationDate = metadata.creationDate
            state.profiles[index] = updated
            enriched = true
        }
        if needsFullReparse && !reparseFailed {
            UserDefaults.standard.set(parseVersion, forKey: parseVersionKey)
        }

        var certificatesEnriched = false
        let certificateEnrichKey = "signing_certificate_enrich_version"
        let certificateEnrichVersion = 1
        if UserDefaults.standard.integer(forKey: certificateEnrichKey) < certificateEnrichVersion {
            for index in state.certificates.indices {
                let item = state.certificates[index]
                guard item.country == nil,
                      item.organization == nil,
                      item.organizationalUnit == nil,
                      item.userID == nil else { continue }
                guard let password = password(for: item),
                      let data = try? Data(contentsOf: certificateURL(for: item)),
                      let metadata = try? SigningParser.certificate(data: data, password: password) else {
                    continue
                }
                var updated = item
                updated.country = metadata.country
                updated.organization = metadata.organization
                updated.organizationalUnit = metadata.organizationalUnit
                updated.userID = metadata.userID
                if updated.teamID.isEmpty {
                    updated.teamID = metadata.teamID
                }
                state.certificates[index] = updated
                certificatesEnriched = true
            }
            UserDefaults.standard.set(certificateEnrichVersion, forKey: certificateEnrichKey)
        }

        if let raw = UserDefaults.standard.string(forKey: selectedCertificateKey), let id = UUID(uuidString: raw) {
            state.selectedCertificateID = state.certificates.contains(where: { $0.id == id }) ? id : state.certificates.first?.id
        } else {
            state.selectedCertificateID = state.certificates.first?.id
        }
        if let raw = UserDefaults.standard.string(forKey: selectedProfileKey), let id = UUID(uuidString: raw) {
            state.selectedProfileID = state.profiles.contains(where: { $0.id == id }) ? id : state.profiles.first?.id
        } else {
            state.selectedProfileID = state.profiles.first?.id
        }
        state.needsSave = enriched || certificatesEnriched
        return state
    }

    private func applyLoadedState(_ state: LoadedSigningState) {
        certificates = state.certificates
        profiles = state.profiles
        selectedCertificateID = state.selectedCertificateID
        selectedProfileID = state.selectedProfileID
        if state.needsSave { save() }
    }

    func refresh() {
        load()
    }

    private func save() {
        SigningDatabase.save(
            certificates,
            collection: "certificates",
            key: { $0.id.uuidString },
            sort: { $0.importedAt.timeIntervalSinceReferenceDate }
        )
        SigningDatabase.save(
            profiles,
            collection: "profiles",
            key: { $0.id.uuidString },
            sort: { $0.importedAt.timeIntervalSinceReferenceDate }
        )
        UserDefaults.standard.set(selectedCertificateID?.uuidString, forKey: selectedCertificateKey)
        UserDefaults.standard.set(selectedProfileID?.uuidString, forKey: selectedProfileKey)
    }
}

enum SigningParser {
    struct CertificateMetadata {
        let commonName: String
        let teamID: String
        let expiresAt: Date?
        var notBefore: Date? = nil
        var serialNumber: String? = nil
        var fingerprint: String? = nil
        var issuer: String? = nil
        var subject: String? = nil
        var country: String? = nil
        var organization: String? = nil
        var organizationalUnit: String? = nil
        var userID: String? = nil
    }

    struct ProfileMetadata {
        let name: String
        let applicationIdentifier: String
        let bundleIDPattern: String
        let teamID: String
        let teamName: String
        let expiresAt: Date?
        let deviceCount: Int
        let isEnterprise: Bool
        var provisionsAllDevices: Bool = false
        var provisionedDevices: [String] = []
        let platforms: [String]
        var certificates: [ProfileCertificate] = []
        var entitlementsData: Data? = nil
        var entitlementKeys: [String] = []
        var entitlementDescriptions: [String: String] = [:]
        var uuid: String? = nil
        var creationDate: Date? = nil
    }

    static func certificate(data: Data, password: String) throws -> CertificateMetadata {
        CertImportLog.add("p12 \(data.count) bytes, password length \(password.count)")

        let openssl = Zsign.certificateDERWithError(p12Data: data, password: password)
        var der = openssl.data
        let opensslResult = der == nil ? "nil (\(openssl.error))" : "\(der!.count) bytes"
        CertImportLog.add("openssl -> " + opensslResult)

        var status: OSStatus = errSecSuccess
        if der == nil {
            var items: CFArray?
            let options = [kSecImportExportPassphrase as String: password] as CFDictionary
            status = SecPKCS12Import(data as CFData, options, &items)
            CertImportLog.add("SecPKCS12Import -> \(status)")

            if status == errSecSuccess,
               let list = items as? [[String: Any]],
               let identityValue = list.first?[kSecImportItemIdentity as String],
               CFGetTypeID(identityValue as CFTypeRef) == SecIdentityGetTypeID() {
                let identity = identityValue as! SecIdentity
                var certificate: SecCertificate?
                if SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate {
                    der = SecCertificateCopyData(certificate) as Data
                }
            }
        }

        guard let der else {
            CertImportLog.add("both parsers failed")
            if status == errSecAuthFailed {
                throw SigningStoreError.badPassword
            }
            throw SigningStoreError.invalidCertificate
        }
        let parsed = SigningX509.parse(der)
        return CertificateMetadata(
            commonName: parsed.commonName ?? "Certificate",
            teamID: parsed.teamID ?? "",
            expiresAt: parsed.notAfter,
            notBefore: parsed.notBefore,
            serialNumber: parsed.serialNumber,
            fingerprint: parsed.fingerprint,
            issuer: parsed.issuer,
            subject: parsed.subject,
            country: parsed.country,
            organization: parsed.organization,
            organizationalUnit: parsed.organizationalUnit,
            userID: parsed.userID
        )
    }

    static func profile(data: Data) throws -> ProfileMetadata {
        guard let payload = plistPayload(from: data),
              let plist = try? PropertyListSerialization.propertyList(from: payload, format: nil) as? [String: Any] else {
            throw SigningStoreError.invalidProfile
        }

        let name = (plist["Name"] as? String) ?? "Provisioning Profile"
        let teamNames = plist["TeamIdentifier"] as? [String] ?? []
        let teamName = (plist["TeamName"] as? String) ?? ""
        let entitlements: [String: Any] = {
            if let dictionary = plist["Entitlements"] as? [String: Any] { return dictionary }
            if let blob = plist["Entitlements"] as? Data,
               let dictionary = try? PropertyListSerialization.propertyList(from: blob, format: nil) as? [String: Any] {
                return dictionary
            }
            return [:]
        }()
        let entitlementsTeam = (entitlements["com.apple.developer.team-identifier"] as? String) ?? ""
        let teamID = teamNames.first ?? entitlementsTeam
        let applicationIdentifier = (entitlements["application-identifier"] as? String)
            ?? (entitlements["com.apple.application-identifier"] as? String)
            ?? ""
        let bundleIDPattern = bundlePattern(from: applicationIdentifier, teamID: teamID)
        let devices = plist["ProvisionedDevices"] as? [String] ?? []
        let provisionsAllDevices = (plist["ProvisionsAllDevices"] as? Bool) ?? false
        let isEnterprise = provisionsAllDevices
        let platforms: [String]
        if let values = plist["Platform"] as? [String] {
            platforms = values
        } else if let value = plist["Platform"] as? String {
            platforms = [value]
        } else {
            platforms = []
        }
        let expiresAt = dateValue(plist["ExpirationDate"])
        let creationDate = dateValue(plist["CreationDate"])
        let profileUUID = plist["UUID"] as? String
        let developerCertificates = (plist["DeveloperCertificates"] as? [Data] ?? []).map { der -> ProfileCertificate in
            let parsed = SigningX509.parse(der)
            return ProfileCertificate(
                id: UUID(),
                commonName: parsed.commonName ?? "Certificate",
                teamID: parsed.teamID ?? "",
                serialNumber: parsed.serialNumber,
                fingerprint: parsed.fingerprint,
                issuer: parsed.issuer,
                subject: parsed.subject,
                notBefore: parsed.notBefore,
                notAfter: parsed.notAfter
            )
        }
        let entitlementsData = (try? PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0))
            ?? (try? PropertyListSerialization.data(fromPropertyList: entitlements, format: .binary, options: 0))
        let entitlementKeys = entitlements.keys.sorted()
        var entitlementDescriptions: [String: String] = [:]
        for (key, value) in entitlements {
            entitlementDescriptions[key] = describeValue(value)
        }

        return ProfileMetadata(
            name: name,
            applicationIdentifier: applicationIdentifier,
            bundleIDPattern: bundleIDPattern,
            teamID: teamID,
            teamName: teamName,
            expiresAt: expiresAt,
            deviceCount: devices.count,
            isEnterprise: isEnterprise,
            provisionsAllDevices: provisionsAllDevices,
            provisionedDevices: devices,
            platforms: platforms,
            certificates: developerCertificates,
            entitlementsData: entitlementsData,
            entitlementKeys: entitlementKeys,
            entitlementDescriptions: entitlementDescriptions,
            uuid: profileUUID,
            creationDate: creationDate
        )
    }

    private static func plistPayload(from data: Data) -> Data? {
        if let content = cmsContent(from: data),
           (try? PropertyListSerialization.propertyList(from: content, format: nil)) != nil {
            return content
        }
        if let start = data.range(of: Data("<?xml".utf8)) ?? data.range(of: Data("<plist".utf8)),
           let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) {
            return data[start.lowerBound..<end.upperBound]
        }
        if let start = data.range(of: Data("bplist00".utf8)) {
            let candidate = Data(data[start.lowerBound..<data.endIndex])
            if (try? PropertyListSerialization.propertyList(from: candidate, format: nil)) != nil {
                return candidate
            }
        }
        return nil
    }

    private struct DERNode {
        let tag: UInt8
        let start: Int
        let end: Int
        let next: Int
    }

    private static func cmsContent(from data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard let top = derNode(bytes, at: 0), top.tag == 0x30 else { return nil }
        var cursor = top.start
        guard let contentType = derNode(bytes, at: cursor), contentType.tag == 0x06 else { return nil }
        cursor = contentType.next
        guard let explicit = derNode(bytes, at: cursor), explicit.tag == 0xA0 else { return nil }
        guard let signedData = derNode(bytes, at: explicit.start), signedData.tag == 0x30 else { return nil }
        var inner = signedData.start
        guard let version = derNode(bytes, at: inner), version.tag == 0x02 else { return nil }
        inner = version.next
        guard let digests = derNode(bytes, at: inner), digests.tag == 0x31 else { return nil }
        inner = digests.next
        guard let encap = derNode(bytes, at: inner), encap.tag == 0x30 else { return nil }
        var content = encap.start
        guard let contentOID = derNode(bytes, at: content), contentOID.tag == 0x06 else { return nil }
        content = contentOID.next
        guard let wrapper = derNode(bytes, at: content), wrapper.tag == 0xA0 else { return nil }
        guard let octets = derNode(bytes, at: wrapper.start) else { return nil }
        if octets.tag == 0x04 {
            return Data(bytes[octets.start..<octets.end])
        }
        if octets.tag == 0x24 {
            var offset = octets.start
            var output: [UInt8] = []
            while offset < octets.end {
                guard let child = derNode(bytes, at: offset), child.tag == 0x04 else { return nil }
                output.append(contentsOf: bytes[child.start..<child.end])
                offset = child.next
            }
            return Data(output)
        }
        return nil
    }

    private static func derNode(_ bytes: [UInt8], at offset: Int) -> DERNode? {
        guard offset >= 0, offset + 2 <= bytes.count else { return nil }
        let tag = bytes[offset]
        var length = Int(bytes[offset + 1])
        var header = 2
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, offset + 2 + count <= bytes.count else { return nil }
            length = 0
            for index in 0..<count {
                length = (length << 8) | Int(bytes[offset + 2 + index])
            }
            header += count
        }
        let start = offset + header
        guard start + length <= bytes.count else { return nil }
        return DERNode(tag: tag, start: start, end: start + length, next: start + length)
    }

    private static func bundlePattern(from applicationIdentifier: String, teamID: String) -> String {
        guard !applicationIdentifier.isEmpty else { return "" }
        if !teamID.isEmpty, applicationIdentifier.hasPrefix(teamID + ".") {
            return String(applicationIdentifier.dropFirst(teamID.count + 1))
        }
        let parts = applicationIdentifier.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2,
           parts[0].count == 10,
           parts[0].allSatisfy({ $0.isUppercase || $0.isNumber }) {
            return String(parts[1])
        }
        return applicationIdentifier
    }

    private static func describeValue(_ value: Any) -> String {
        if let string = value as? String { return string }
        if let bool = value as? Bool { return bool ? "true" : "false" }
        if let number = value as? NSNumber { return number.stringValue }
        if let array = value as? [Any] {
            let parts = array.prefix(4).map { describeValue($0) }
            let suffix = array.count > 4 ? ", …" : ""
            return "[" + parts.joined(separator: ", ") + suffix + "]"
        }
        if let dict = value as? [String: Any] {
            let parts = dict.keys.sorted().prefix(4).map { key in
                "\(key): \(describeValue(dict[key]!))"
            }
            let suffix = dict.count > 4 ? ", …" : ""
            return "{" + parts.joined(separator: ", ") + suffix + "}"
        }
        if let data = value as? Data { return "<\(data.count) bytes>" }
        return String(describing: value)
    }

    private static func dateValue(_ raw: Any?) -> Date? {
        if let date = raw as? Date { return date }
        if let number = raw as? NSNumber { return Date(timeIntervalSince1970: number.doubleValue) }
        if let string = raw as? String {
            let iso = ISO8601DateFormatter()
            return iso.date(from: string)
        }
        return nil
    }
}

private enum SigningX509 {
    struct Parsed {
        let commonName: String?
        let organization: String?
        let organizationalUnit: String?
        let userID: String?
        let country: String?
        let teamID: String?
        let issuerCommonName: String?
        let issuerOrganization: String?
        let serialNumber: String?
        let notBefore: Date?
        let notAfter: Date?
        let fingerprint: String
        let subject: String
        let issuer: String
    }

    private struct NameInfo {
        var commonName: String?
        var organization: String?
        var organizationalUnit: String?
        var userID: String?
        var country: String?

        var text: String {
            var parts: [String] = []
            if let commonName { parts.append("CN=\(commonName)") }
            if let organizationalUnit { parts.append("OU=\(organizationalUnit)") }
            if let organization { parts.append("O=\(organization)") }
            if let country { parts.append("C=\(country)") }
            if let userID { parts.append("UID=\(userID)") }
            return parts.joined(separator: ", ")
        }
    }

    static func parse(_ data: Data) -> Parsed {
        let fingerprint = sha256(data)
        let empty = Parsed(
            commonName: nil,
            organization: nil,
            organizationalUnit: nil,
            userID: nil,
            country: nil,
            teamID: nil,
            issuerCommonName: nil,
            issuerOrganization: nil,
            serialNumber: nil,
            notBefore: nil,
            notAfter: nil,
            fingerprint: fingerprint,
            subject: "",
            issuer: ""
        )

        guard let certificate = try? X509.Certificate(derEncoded: Array(data)) else {
            return empty
        }

        let subject = nameInfo(certificate.subject)
        let issuer = nameInfo(certificate.issuer)

        var teamID = subject.organizationalUnit?.trimmingCharacters(in: .whitespacesAndNewlines)
        if teamID?.isEmpty != false {
            teamID = teamIDFromCommonName(subject.commonName)
        }
        if teamID?.isEmpty != false {
            teamID = subject.userID?.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return Parsed(
            commonName: subject.commonName,
            organization: subject.organization,
            organizationalUnit: subject.organizationalUnit,
            userID: subject.userID,
            country: subject.country,
            teamID: teamID?.isEmpty == false ? teamID : nil,
            issuerCommonName: issuer.commonName,
            issuerOrganization: issuer.organization,
            serialNumber: hex(Array(certificate.serialNumber.bytes)),
            notBefore: certificate.notValidBefore,
            notAfter: certificate.notValidAfter,
            fingerprint: fingerprint,
            subject: subject.text,
            issuer: issuer.text
        )
    }

    private static func teamIDFromCommonName(_ commonName: String?) -> String? {
        guard let commonName,
              let start = commonName.lastIndex(of: "("),
              let end = commonName.lastIndex(of: ")"),
              start < end else { return nil }
        let candidate = String(commonName[commonName.index(after: start)..<end])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate.count == 10,
              candidate.allSatisfy({ $0.isUppercase || $0.isNumber }) else { return nil }
        return candidate
    }

    private static func nameInfo(_ name: DistinguishedName) -> NameInfo {
        var info = NameInfo()
        for rdn in name {
            for attribute in rdn {
                guard let value = String(attribute.value) else { continue }
                switch attribute.type {
                case [2, 5, 4, 3]:
                    info.commonName = value
                case [2, 5, 4, 6]:
                    info.country = value
                case [2, 5, 4, 10]:
                    info.organization = value
                case [2, 5, 4, 11]:
                    info.organizationalUnit = value
                case [0, 9, 2342, 19200300, 100, 1, 1]:
                    info.userID = value
                default:
                    break
                }
            }
        }
        return info
    }

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined()
    }

    private static func sha256(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}
