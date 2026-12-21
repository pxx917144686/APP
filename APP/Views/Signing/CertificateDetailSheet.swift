import SwiftUI
import UIKit

struct CertificateDetailSheet: View {
    let certificate: SigningCertificate
    let profile: SigningProfile?
    var onShowEntitlements: (() -> Void)? = nil
    var currentDeviceUDID: String = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) var themeManager

    private var profileCertificate: ProfileCertificate? {
        let certs = profile?.certificates ?? []
        if let match = certs.first(where: { !certificate.teamID.isEmpty && $0.teamID == certificate.teamID }) {
            return match
        }
        return certs.first
    }

    private var usesProfileCertificate: Bool {
        certificate.fingerprint == nil && certificate.serialNumber == nil && profileCertificate != nil
    }

    private var commonName: String {
        usesProfileCertificate ? (profileCertificate?.commonName ?? certificate.commonName) : certificate.commonName
    }

    private var teamID: String {
        let value = usesProfileCertificate ? (profileCertificate?.teamID ?? "") : certificate.teamID
        return value.isEmpty ? "—" : value
    }

    private var serialNumber: String {
        let value = usesProfileCertificate ? (profileCertificate?.serialNumber ?? "") : (certificate.serialNumber ?? "")
        return value.isEmpty ? "—" : value
    }

    private var fingerprint: String {
        let value = usesProfileCertificate ? (profileCertificate?.fingerprint ?? "") : (certificate.fingerprint ?? "")
        return value.isEmpty ? "—" : value
    }

    private var issuer: String {
        let value = usesProfileCertificate ? (profileCertificate?.issuer ?? "") : (certificate.issuer ?? "")
        return value.isEmpty ? "—" : value
    }

    private var subject: String {
        let value = usesProfileCertificate ? (profileCertificate?.subject ?? "") : (certificate.subject ?? "")
        return value.isEmpty ? "—" : value
    }

    private var notBefore: Date? {
        usesProfileCertificate ? profileCertificate?.notBefore : certificate.notBefore
    }

    private var notAfter: Date? {
        usesProfileCertificate ? profileCertificate?.notAfter : certificate.expiresAt
    }

    private var entitlementCount: Int {
        profileEntitlements.count
    }

    private static var parsedValuesCache: [String: [String: Any]] = [:]

    private var profileEntitlements: [String: Any] {
        guard let profile, let data = profile.entitlementsData else { return [:] }
        let cacheKey = "\(profile.id)-\(data.count)"
        if let cached = Self.parsedValuesCache[cacheKey] { return cached }
        let dictionary = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]) ?? [:]
        Self.parsedValuesCache[cacheKey] = dictionary
        return dictionary
    }

    private var appGroups: [String] {
        profileEntitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    private var keychainGroups: [String] {
        profileEntitlements["keychain-access-groups"] as? [String] ?? []
    }

    private var applicationIdentifier: String {
        (profileEntitlements["application-identifier"] as? String) ?? profile?.applicationIdentifier ?? "—"
    }

    private var getTaskAllow: String {
        guard let value = profileEntitlements["get-task-allow"] as? Bool else { return "—" }
        return value ? "true" : "false"
    }

    private var apsEnvironment: String {
        (profileEntitlements["aps-environment"] as? String) ?? "—"
    }

    private var certificateStatus: String {
        guard let notAfter else { return "sign_cert_detail_unknown".localized }
        return notAfter < Date() ? "sign_cert_detail_expired".localized : "sign_cert_detail_valid".localized
    }

    private var statusColor: Color {
        guard let notAfter else { return .gray }
        return notAfter < Date() ? ThemeManager.shared.statusDanger : ThemeManager.shared.statusSuccess
    }

    private var daysRemaining: Int? {
        guard let notAfter else { return nil }
        return Calendar.current.dateComponents([.day], from: Date(), to: notAfter).day
    }

    private var validityText: String {
        guard let daysRemaining else { return "—" }
        if daysRemaining < 0 {
            return String(format: "sign_cert_detail_days_expired".localized, abs(daysRemaining))
        }
        return String(format: "sign_cert_detail_days_left".localized, daysRemaining)
    }

    private var purposeText: String {
        let lowered = commonName.lowercased()
        if lowered.contains("distribution") {
            return "sign_cert_detail_purpose_distribution".localized
        }
        if lowered.contains("development") || lowered.contains("developer") {
            return "sign_cert_detail_purpose_development".localized
        }
        return "sign_cert_detail_purpose_unknown".localized
    }

    private var sourceText: String {
        usesProfileCertificate ? "sign_cert_detail_source_profile".localized : "sign_cert_detail_source_p12".localized
    }

    private var profileTypeText: String {
        guard let profile else { return "—" }
        if profile.isEnterprise { return "sign_cert_detail_profile_type_enterprise".localized }
        let name = profile.displayName.lowercased()
        if name.contains("appstore") || name.contains("app store") {
            return "sign_cert_detail_profile_type_appstore".localized
        }
        if name.contains("adhoc") || name.contains("ad hoc") {
            return "sign_cert_detail_profile_type_adhoc".localized
        }
        if name.contains("development") || name.contains("developer") || getTaskAllow == "true" {
            return "sign_cert_detail_profile_type_development".localized
        }
        if profile.deviceCount == 0, profile.provisionsAllDevices != true {
            return "sign_cert_detail_profile_type_appstore".localized
        }
        if profile.isWildcard { return "sign_cert_detail_profile_type_wildcard".localized }
        return "sign_cert_detail_profile_type_unknown".localized
    }

    private var certificateMatchesProfile: (text: String, color: Color)? {
        guard let profile, let certificates = profile.certificates, !certificates.isEmpty else { return nil }
        let raw = certificate.fingerprint ?? profileCertificate?.fingerprint ?? ""
        let target = normalizedFingerprint(raw)
        guard !target.isEmpty else { return nil }
        let matched = certificates.contains {
            let candidate = normalizedFingerprint($0.fingerprint ?? "")
            return !candidate.isEmpty && candidate == target
        }
        return matched
            ? ("sign_cert_detail_match_yes".localized, ThemeManager.shared.statusSuccess)
            : ("sign_cert_detail_match_no".localized, ThemeManager.shared.statusDanger)
    }

    private func normalizedFingerprint(_ value: String) -> String {
        value.replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
            .uppercased()
    }

    private var profileDevicesText: String {
        guard let profile else { return "—" }
        if profile.isEnterprise { return "sign_cert_detail_profile_devices_enterprise".localized }
        return String(format: "sign_cert_detail_profile_devices_value".localized, profile.deviceCount)
    }

    var embeddedInStack: Bool = false

    @ViewBuilder
    var body: some SwiftUI.View {
        if embeddedInStack {
            chrome
        } else {
            NavigationView { chrome }
                .navigationViewStyle(.stack)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var chrome: some SwiftUI.View {
        ScrollView {
            VStack(spacing: 14) {
                header
                overviewCard
                certificateFieldsCard
                if profile != nil {
                    profileCard
                }
                appGroupCard
                entitlementCard
            }
            .padding(16)
        }
        .background {
            LiquidGlassBackdrop()
                .environment(themeManager)
        }
        .navigationTitle("sign_cert_detail_title".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("back".localized) { dismiss() }
                    .font(.app(size: 14, weight: .semibold))
            }
        }
    }

    private var header: some SwiftUI.View {
        ZStack {
            RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [themeManager.accentColor.opacity(0.22), Color.cyan.opacity(0.08), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [themeManager.accentColor.hdrAccent, themeManager.accentColor.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 44, height: 44)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(certificate.displayName)
                        .font(.app(size: 16, weight: .bold))
                        .lineLimit(1)
                    Text(commonName)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        tag(teamID == "—" ? "TEAM —" : "TEAM \(teamID)", color: themeManager.accentColor)
                        tag(certificateStatus, color: statusColor)
                        if let notAfter {
                            tag(dateText(notAfter), color: notAfter < Date() ? ThemeManager.shared.statusDanger : ThemeManager.shared.statusSuccess)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous).strokeBorder(themeManager.accentColor.opacity(0.18), lineWidth: 0.5))
    }

    private var overviewCard: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                Text("sign_cert_detail_overview".localized)
                    .font(.app(size: 13, weight: .bold))
            }

            Text("sign_cert_detail_overview_hint".localized)
                .font(.app(size: 10))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            detailRow("sign_cert_detail_status".localized, certificateStatus, mono: false, color: statusColor)
            divider
            detailRow("sign_cert_detail_validity".localized, validityText, mono: true, color: (daysRemaining ?? 0) < 0 ? ThemeManager.shared.statusDanger : .secondary)
            divider
            detailRow("sign_cert_detail_purpose".localized, purposeText, mono: false)
            divider
            detailRow("sign_cert_detail_source".localized, sourceText, mono: false)
        }
        .padding(13)
        .themedGlassCard(cornerRadius: AppCorner.r(16))
    }

    private var certificateFieldsCard: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("sign_cert_detail_cert_fields".localized, icon: "key.horizontal.fill")

            if usesProfileCertificate {
                infoLine("sign_cert_detail_from_profile".localized, color: .secondary)
            } else if certificate.fingerprint == nil {
                infoLine("sign_cert_detail_unavailable".localized, color: ThemeManager.shared.statusWarning)
            }

            fieldRow("sign_cert_detail_common_name".localized, commonName, caption: "sign_cert_detail_caption_cn".localized, mono: false)
            if let userID = certificate.userID, !userID.isEmpty {
                divider
                fieldRow("sign_cert_detail_user_id".localized, userID, caption: nil, mono: true)
            }
            if let organization = certificate.organization, !organization.isEmpty {
                divider
                fieldRow("sign_cert_detail_org".localized, organization, caption: nil, mono: false)
            }
            if let unit = certificate.organizationalUnit, !unit.isEmpty {
                divider
                fieldRow("sign_cert_detail_org_unit".localized, unit, caption: nil, mono: true)
            }
            if let country = certificate.country, !country.isEmpty {
                divider
                fieldRow("sign_cert_detail_country".localized, country, caption: nil, mono: false)
            }
            divider
            fieldRow("sign_cert_detail_team".localized, teamID, caption: "sign_cert_detail_caption_team".localized, mono: true)
            divider
            fieldRow("sign_cert_detail_serial".localized, serialNumber, caption: "sign_cert_detail_caption_serial".localized, mono: true)
            divider
            fieldRow("sign_cert_detail_not_before".localized, notBefore.map(dateText) ?? "—", caption: "sign_cert_detail_caption_not_before".localized, mono: true)
            divider
            fieldRow("sign_cert_detail_not_after".localized, notAfter.map(dateText) ?? "—", caption: "sign_cert_detail_caption_not_after".localized, mono: true, highlight: (notAfter ?? .distantFuture) < Date())
            divider
            fieldRow("sign_cert_detail_issuer".localized, issuer, caption: "sign_cert_detail_caption_issuer".localized, mono: false)
            divider
            fieldRow("sign_cert_detail_subject".localized, subject, caption: "sign_cert_detail_caption_subject".localized, mono: false)
            divider
            fieldRow("sign_cert_detail_fingerprint".localized, fingerprint, caption: "sign_cert_detail_caption_fingerprint".localized, mono: true, multiline: true)
        }
        .padding(13)
        .themedGlassCard(cornerRadius: AppCorner.r(16))
    }

    private var profileCard: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("sign_cert_detail_profile_title".localized, icon: "doc.badge.gearshape.fill")

            if let profile {
                fieldRow("sign_cert_detail_profile_name".localized, profile.displayName, caption: nil, mono: false)
                divider
                fieldRow("sign_cert_detail_profile_appid".localized, profile.applicationIdentifier.isEmpty ? "—" : profile.applicationIdentifier, caption: "sign_cert_detail_caption_appid".localized, mono: true)
                divider
                fieldRow("sign_cert_detail_profile_team".localized, profile.teamID.isEmpty ? "—" : "\(profile.teamName) (\(profile.teamID))", caption: nil, mono: false)
                if let profileUUID = profile.profileUUID, !profileUUID.isEmpty {
                    divider
                    fieldRow("sign_cert_detail_profile_uuid".localized, profileUUID, caption: nil, mono: true)
                }
                if let creationDate = profile.creationDate {
                    divider
                    fieldRow("sign_cert_detail_profile_created".localized, dateText(creationDate), caption: nil, mono: true)
                }
                divider
                fieldRow("sign_cert_detail_profile_expiry".localized, profile.expiresAt.map(dateText) ?? "—", caption: "sign_cert_detail_caption_profile_expiry".localized, mono: true, highlight: (profile.expiresAt ?? .distantFuture) < Date())
                divider
                fieldRow("sign_cert_detail_profile_devices".localized, profileDevicesText, caption: "sign_cert_detail_caption_devices".localized, mono: false)
                if let devices = profile.provisionedDevices, !devices.isEmpty {
                    deviceList(devices)
                }
                divider
                fieldRow("sign_cert_detail_profile_type".localized, profileTypeText, caption: nil, mono: false)
                if !profile.platforms.isEmpty {
                    divider
                    fieldRow("sign_cert_detail_profile_platforms".localized, profile.platforms.joined(separator: ", "), caption: nil, mono: true)
                }
                divider
                fieldRow("sign_cert_detail_profile_certs".localized, "\(profile.certificates?.count ?? 0)", caption: nil, mono: true)
                if let match = certificateMatchesProfile {
                    divider
                    HStack(spacing: 6) {
                        Text("sign_cert_detail_cert_match".localized)
                            .font(.app(size: 9, weight: .semibold))
                            .foregroundStyle(themeManager.textSecondary)
                        Spacer(minLength: 6)
                        Text(match.text)
                            .font(.app(size: 10, weight: .semibold))
                            .foregroundStyle(match.color)
                    }
                    .padding(.vertical, 6)
                }
                divider
                fieldRow("sign_cert_detail_profile_entitlements".localized, "\(entitlementCount)", caption: "sign_cert_detail_caption_entitlements".localized, mono: true)
            }
        }
        .padding(13)
        .themedGlassCard(cornerRadius: AppCorner.r(16))
    }

    private func deviceList(_ devices: [String]) -> some SwiftUI.View {
        VStack(alignment: .leading, spacing: 4) {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(devices, id: \.self) { udid in
                        let isCurrent = !currentDeviceUDID.isEmpty
                            && udid.caseInsensitiveCompare(currentDeviceUDID) == .orderedSame
                        HStack(spacing: 6) {
                            Text(udid)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(isCurrent ? themeManager.accentForeground : themeManager.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .textSelection(.enabled)
                            Spacer(minLength: 4)
                            if isCurrent {
                                Text("sign_cert_detail_current_device".localized)
                                    .font(.app(size: 7, weight: .bold))
                                    .foregroundStyle(themeManager.accentForeground)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(themeManager.accentColor.opacity(0.12)))
                            }
                        }
                    }
                }
                .padding(.top, 5)
            } label: {
                Text(String(format: "sign_cert_detail_devices_list".localized, devices.count))
                    .font(.app(size: 9.5, weight: .semibold))
                    .foregroundStyle(themeManager.textSecondary)
            }
            .tint(themeManager.accentColor)
        }
        .padding(.vertical, 4)
    }

    private var appGroupCard: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 9) {
            sectionHeader("sign_cert_detail_app_groups".localized, icon: "square.stack.3d.up.fill")

            if appGroups.isEmpty {
                Text("sign_cert_detail_app_groups_empty".localized)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(appGroups, id: \.self) { group in
                        HStack(spacing: 5) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.cyan)
                            Text(group)
                                .font(.system(size: 9.5, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(9)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.cyan.opacity(0.06))
                )
            }

            Text("sign_cert_detail_app_groups_hint".localized)
                .font(.app(size: 9.5))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if !keychainGroups.isEmpty {
                Text("sign_cert_detail_keychain_groups".localized)
                    .font(.app(size: 9, weight: .semibold))
                    .foregroundStyle(themeManager.textSecondary)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(keychainGroups, id: \.self) { group in
                        Text(group)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(themeManager.textSecondary)
                            .textSelection(.enabled)
                    }
                }
            }

            HStack(spacing: 10) {
                miniMeta("sign_cert_detail_app_identifier".localized, applicationIdentifier)
                miniMeta("sign_cert_detail_get_task_allow".localized, getTaskAllow)
                miniMeta("sign_cert_detail_aps".localized, apsEnvironment)
            }
            .padding(.top, 2)
        }
        .padding(13)
        .themedGlassCard(cornerRadius: AppCorner.r(16))
    }

    private struct EntitlementDetailItem: Identifiable {
        let key: String
        let info: SigningEntitlementInfo
        let value: String
        var id: String { key }
    }

    private struct EntitlementCategoryCount: Identifiable {
        let category: SigningEntitlementCategory
        let count: Int
        var id: String { category.rawValue }
    }

    private var entitlementItems: [EntitlementDetailItem] {
        let descriptions = profile?.entitlementDescriptions ?? [:]
        return profileEntitlements.keys.map { key in
            EntitlementDetailItem(
                key: key,
                info: SigningEntitlementCatalog.info(for: key, profileDescription: descriptions[key]),
                value: profileEntitlements[key].map { SigningEntitlementFormatter.text(for: $0) } ?? ""
            )
        }
        .sorted { lhs, rhs in
            if lhs.info.category.sortOrder != rhs.info.category.sortOrder {
                return lhs.info.category.sortOrder < rhs.info.category.sortOrder
            }
            return lhs.key.localizedStandardCompare(rhs.key) == .orderedAscending
        }
    }

    private var entitlementCategoryCounts: [EntitlementCategoryCount] {
        Dictionary(grouping: entitlementItems, by: \.info.category)
            .map { EntitlementCategoryCount(category: $0.key, count: $0.value.count) }
            .sorted { $0.category.sortOrder < $1.category.sortOrder }
    }

    private var entitlementCard: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                Text("sign_cert_detail_entitlements".localized)
                    .font(.app(size: 13, weight: .bold))
                Spacer()
                Text("\(entitlementItems.count)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
            }

            if profile == nil {
                Text("sign_cert_detail_no_profile".localized)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
            } else if entitlementItems.isEmpty {
                Text("sign_entitlements_empty".localized)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(entitlementCategoryCounts) { item in
                            HStack(spacing: 3) {
                                Image(systemName: item.category.icon)
                                    .font(.system(size: 7.5, weight: .bold))
                                Text(item.category.title)
                                    .font(.app(size: 8.5, weight: .semibold))
                                Text("\(item.count)")
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                            }
                            .foregroundStyle(themeManager.accentForeground)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(themeManager.accentColor.opacity(0.09)))
                        }
                    }
                }

                VStack(spacing: 7) {
                    ForEach(entitlementItems) { item in
                        entitlementDetailRow(item)
                    }
                }

                if let onShowEntitlements {
                    Button(action: onShowEntitlements) {
                        HStack(spacing: 5) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 10, weight: .bold))
                            Text("sign_entitlements_open".localized)
                                .font(.app(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(themeManager.capsuleForeground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .liquidGlassActionCapsule()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(13)
        .themedGlassCard(cornerRadius: AppCorner.r(16))
    }

    private func entitlementDetailRow(_ item: EntitlementDetailItem) -> some SwiftUI.View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: item.info.category.icon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                Text(item.info.title)
                    .font(.app(size: 11.5, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                    .lineLimit(1)
                if item.info.isCritical {
                    Text("sign_entitlements_critical".localized)
                        .font(.app(size: 6.5, weight: .bold))
                        .foregroundStyle(ThemeManager.shared.statusWarning)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(ThemeManager.shared.statusWarning.opacity(0.12)))
                }
                Spacer(minLength: 4)
                Button {
                    UIPasteboard.general.string = "\(item.key) = \(item.value)"
                    SoundEffects.play(.copy)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(themeManager.textSecondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }

            Text(item.key)
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(themeManager.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text(item.info.description)
                .font(.app(size: 9.5))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if !item.value.isEmpty {
                Text(item.value)
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(themeManager.textPrimary.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(themeManager.subtleFill(0.04))
                    )
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(themeManager.subtleFill(0.02))
        )
    }

    private func sectionHeader(_ title: String, icon: String) -> some SwiftUI.View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(themeManager.accentForeground)
            Text(title)
                .font(.app(size: 12.5, weight: .bold))
            Spacer()
        }
        .padding(.bottom, 6)
    }

    private func infoLine(_ text: String, color: Color) -> some SwiftUI.View {
        HStack(spacing: 5) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 9))
            Text(text)
                .font(.app(size: 9))
        }
        .foregroundStyle(color)
        .padding(.bottom, 6)
    }

    private func fieldRow(_ title: String, _ value: String, caption: String?, mono: Bool, multiline: Bool = false, highlight: Bool = false) -> some SwiftUI.View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.app(size: 9, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)
            Text(value)
                .font(.app(size: mono ? 10 : 11, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundStyle(highlight ? ThemeManager.shared.statusDanger : .primary)
                .lineLimit(multiline ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(.app(size: 8.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
    }

    private func detailRow(_ title: String, _ value: String, mono: Bool, color: Color = .primary) -> some SwiftUI.View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.app(size: 9.5, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)
                .frame(width: 60, alignment: .leading)
            Text(value)
                .font(.app(size: mono ? 9.5 : 10, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func miniMeta(_ title: String, _ value: String) -> some SwiftUI.View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.app(size: 7.5))
                .foregroundStyle(themeManager.textSecondary)
            Text(value)
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(themeManager.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var divider: some SwiftUI.View {
        Rectangle()
            .fill(themeManager.subtleFill(0.06))
            .frame(height: 0.5)
    }

    private func tag(_ text: String, color: Color) -> some SwiftUI.View {
        Text(text)
            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func dateText(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}
