import SwiftUI
import UIKit
import ZsignSwift

struct SigningCredentialsCenterView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case certificates
        case profiles

        var id: String { rawValue }

        var title: String {
            switch self {
            case .certificates: return "sign_cert_section".localized
            case .profiles: return "sign_profile_section".localized
            }
        }
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all
        case valid
        case expiring
        case expired
        case unpaired

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "sign_center_filter_all".localized
            case .valid: return "sign_center_filter_valid".localized
            case .expiring: return "sign_center_filter_expiring".localized
            case .expired: return "sign_center_filter_expired".localized
            case .unpaired: return "sign_center_filter_unpaired".localized
            }
        }
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case recent
        case expiry
        case name
        case usage

        var id: String { rawValue }

        var title: String {
            switch self {
            case .recent: return "sign_center_sort_recent".localized
            case .expiry: return "sign_center_sort_expiry".localized
            case .name: return "sign_center_sort_name".localized
            case .usage: return "sign_center_sort_usage".localized
            }
        }

        var icon: String {
            switch self {
            case .recent: return "clock"
            case .expiry: return "calendar"
            case .name: return "textformat.abc"
            case .usage: return "chart.bar"
            }
        }
    }

    enum ItemStatus {
        case valid
        case expiring
        case expired
        case unknown

        @MainActor var color: Color {
            switch self {
            case .valid: return ThemeManager.shared.statusSuccess
            case .expiring: return ThemeManager.shared.statusWarning
            case .expired: return ThemeManager.shared.statusDanger
            case .unknown: return .secondary
            }
        }

        var title: String {
            switch self {
            case .valid: return "sign_center_filter_valid".localized
            case .expiring: return "sign_center_filter_expiring".localized
            case .expired: return "sign_center_filter_expired".localized
            case .unknown: return "sign_cert_detail_unknown".localized
            }
        }
    }

    private enum PendingDelete: Identifiable {
        case certificate(SigningCertificate)
        case profile(SigningProfile)

        var id: String {
            switch self {
            case .certificate(let certificate): return "cert-\(certificate.id.uuidString)"
            case .profile(let profile): return "profile-\(profile.id.uuidString)"
            }
        }

        var title: String {
            switch self {
            case .certificate: return "sign_center_delete_cert".localized
            case .profile: return "sign_center_delete_profile".localized
            }
        }

        var name: String {
            switch self {
            case .certificate(let certificate): return certificate.displayName
            case .profile(let profile): return profile.displayName
            }
        }
    }

    let onImportCertificate: () -> Void
    let onImportProfile: () -> Void

    @ObservedObject private var store = SigningStore.shared
    @ObservedObject private var history = SigningHistoryStore.shared
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    @State private var tab: Tab = .certificates
    @State private var filter: Filter = .all
    @State private var sortOrder: SortOrder = .recent
    @State private var query = ""
    @State private var pendingDelete: PendingDelete?
    @State private var detailCertificate: SigningCertificate?
    @State private var checkingID: UUID?
    @State private var shareFile: ShareFile?
    @AppStorage("signingDeviceUDID") private var currentDeviceUDID = ""

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidGlassBackdrop()
                    .environment(themeManager)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 12) {
                        summaryRow
                        Picker("", selection: $tab) {
                            ForEach(Tab.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        filterRow
                        if tab == .certificates {
                            certificateList
                        } else {
                            profileList
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 24)
                }
                .refreshable {
                    store.refresh()
                }
            }
            .navigationTitle("sign_center_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "search".localized
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            dismiss()
                            onImportCertificate()
                        } label: {
                            Label("sign_import_cert".localized, systemImage: "key.horizontal")
                        }
                        Button {
                            dismiss()
                            onImportProfile()
                        } label: {
                            Label("sign_import_profile".localized, systemImage: "doc.badge.gearshape")
                        }
                        Divider()
                        Button {
                            SoundEffects.play(.scan)
                            store.refresh()
                        } label: {
                            Label("sign_center_refresh".localized, systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("back".localized) { dismiss() }
                        .font(.app(size: 14, weight: .semibold))
                }
            }
        }
        .confirmationDialog(
            pendingDelete?.title ?? "",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { item in
            Button("delete".localized, role: .destructive) {
                performDelete(item)
            }
            Button("cancel".localized, role: .cancel) { }
        } message: { item in
            Text(item.name)
        }
        .sheet(item: $detailCertificate) { certificate in
            CertificateDetailSheet(
                certificate: certificate,
                profile: bestProfile(for: certificate),
                currentDeviceUDID: currentDeviceUDID
            )
            .environment(themeManager)
        }
        .sheet(item: $shareFile) { file in
            ActivityView(items: [file.url])
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if store.certificates.isEmpty, !store.profiles.isEmpty {
                tab = .profiles
            }
        }
    }

    private var summaryRow: some View {
        HStack(spacing: 9) {
            Button {
                SoundEffects.play(.tick)
                withAnimation(.spring(response: 0.19, dampingFraction: 0.85)) {
                    tab = .certificates
                    filter = .all
                }
            } label: {
                summaryTile(
                    count: store.certificates.count,
                    title: "sign_cert_section".localized,
                    icon: "key.horizontal.fill",
                    color: themeManager.accentColor
                )
            }
            .buttonStyle(.plain)

            Button {
                SoundEffects.play(.tick)
                withAnimation(.spring(response: 0.19, dampingFraction: 0.85)) {
                    tab = .profiles
                    filter = .all
                }
            } label: {
                summaryTile(
                    count: store.profiles.count,
                    title: "sign_profile_section".localized,
                    icon: "doc.badge.gearshape.fill",
                    color: .cyan
                )
            }
            .buttonStyle(.plain)

            Button {
                SoundEffects.play(.tick)
                let unpairedCertificates = store.certificates.filter { profiles(for: $0).isEmpty }.count
                withAnimation(.spring(response: 0.19, dampingFraction: 0.85)) {
                    tab = unpairedCertificates > 0 ? .certificates : .profiles
                    filter = .unpaired
                }
            } label: {
                summaryTile(
                    count: unpairedCount,
                    title: "sign_center_filter_unpaired".localized,
                    icon: "link.badge.plus",
                    color: unpairedCount > 0 ? ThemeManager.shared.statusWarning : ThemeManager.shared.statusSuccess
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func summaryTile(count: Int, title: String, icon: String, color: Color) -> some SwiftUI.View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(color)
                Text("\(count)")
                    .font(.system(size: 18, weight: .heavy, design: .monospaced))
                    .foregroundStyle(themeManager.textPrimary)
            }
            Text(title)
                .font(.app(size: 9))
                .foregroundStyle(themeManager.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(color.opacity(0.16), lineWidth: 0.5)
        )
    }

    private var filterRow: some SwiftUI.View {
        HStack(spacing: 8) {
            filterBar
            sortMenu
        }
    }

    private var sortMenu: some SwiftUI.View {
        Menu {
            ForEach(SortOrder.allCases) { item in
                Button {
                    SoundEffects.play(.tick)
                    withAnimation(.easeInOut(duration: 0.11)) {
                        sortOrder = item
                    }
                } label: {
                    Label(item.title, systemImage: sortOrder == item ? "checkmark" : item.icon)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(themeManager.subtleFill(0.05))
                )
        }
    }

    private var filterBar: some SwiftUI.View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Filter.allCases) { item in
                    Button {
                        SoundEffects.play(.tick)
                        withAnimation(.easeInOut(duration: 0.11)) {
                            filter = item
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(item.title)
                                .font(.app(size: 10, weight: .semibold))
                            Text("\(count(for: item))")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                        }
                        .foregroundStyle(filter == item ? themeManager.onAccent : themeManager.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(filter == item
                                           ? AnyShapeStyle(themeManager.accentColor)
                                           : AnyShapeStyle(themeManager.subtleFill(0.05)))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var certificateList: some SwiftUI.View {
        if filteredCertificates.isEmpty {
            emptyState(
                "sign_center_empty_cert".localized,
                icon: "key.horizontal",
                actionTitle: "sign_import_cert".localized,
                action: {
                    dismiss()
                    onImportCertificate()
                }
            )
        } else {
            let usage = certificateUsageIndex
            VStack(spacing: 9) {
                ForEach(filteredCertificates) { certificate in
                    certificateRow(certificate, usage: usage[certificate.id] ?? (0, nil))
                }
            }
        }
    }

    @ViewBuilder
    private var profileList: some SwiftUI.View {
        if filteredProfiles.isEmpty {
            emptyState(
                "sign_center_empty_profile".localized,
                icon: "doc.badge.gearshape",
                actionTitle: "sign_import_profile".localized,
                action: {
                    dismiss()
                    onImportProfile()
                }
            )
        } else {
            let usage = profileUsageIndex
            VStack(spacing: 9) {
                ForEach(filteredProfiles) { profile in
                    profileRow(profile, usage: usage[profile.id] ?? (0, nil))
                }
            }
        }
    }

    private func emptyState(
        _ text: String,
        icon: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some SwiftUI.View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(themeManager.textSecondary)
            Text(text)
                .font(.app(size: 12))
                .foregroundStyle(themeManager.textSecondary)
            Button(action: action) {
                Text(actionTitle)
                    .font(.app(size: 10, weight: .semibold))
                    .foregroundStyle(themeManager.capsuleForeground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .liquidGlassActionCapsule()
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private func certificateRow(
        _ certificate: SigningCertificate,
        usage: (count: Int, last: Date?)
    ) -> some SwiftUI.View {
        let status = itemStatus(certificate.expiresAt)
        let matchedProfiles = profiles(for: certificate)
        let isSelected = store.selectedCertificateID == certificate.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(status.color)
                    .frame(width: 8, height: 8)
                    .shadow(color: status.color.opacity(0.6), radius: 3)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(certificate.displayName)
                            .font(.app(size: 13, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                            .lineLimit(1)
                        if isSelected {
                            badge("sign_center_current".localized, color: themeManager.accentColor)
                        }
                    }
                    Text(certificate.commonName)
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                if checkingID == certificate.id {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(themeManager.accentColor)
                }

                Menu {
                    certificateMenu(certificate)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(themeManager.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(themeManager.subtleFill(0.05)))
                }
            }

            HStack(spacing: 5) {
                badge(purposeText(certificate), color: .secondary)
                if !teamID(for: certificate).isEmpty {
                    metaChip("TEAM \(teamID(for: certificate))")
                }
                if let expiresAt = certificate.expiresAt {
                    badge(dateText(expiresAt), color: status.color)
                }
            }

            HStack(spacing: 6) {
                Text(usageText(usage))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(themeManager.textTertiary)
                Spacer(minLength: 4)
                if matchedProfiles.isEmpty {
                    Text("sign_center_missing_profile".localized)
                        .font(.app(size: 8, weight: .semibold))
                        .foregroundStyle(ThemeManager.shared.statusWarning)
                } else {
                    Text(String(format: "sign_center_profile_count".localized, matchedProfiles.count))
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(themeManager.surfacePrimary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isSelected ? themeManager.accentColor.opacity(0.35) : themeManager.subtleFill(0.06), lineWidth: isSelected ? 0.8 : 0.5)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            SoundEffects.play(.tick)
            store.selectCertificate(certificate.id)
        }
        .contextMenu {
            certificateMenu(certificate)
        }
    }

    private func profileRow(
        _ profile: SigningProfile,
        usage: (count: Int, last: Date?)
    ) -> some SwiftUI.View {
        let status = itemStatus(profile.expiresAt)
        let matchedCertificates = certificates(for: profile)
        let isSelected = store.selectedProfileID == profile.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(status.color)
                    .frame(width: 8, height: 8)
                    .shadow(color: status.color.opacity(0.6), radius: 3)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(profile.displayName)
                            .font(.app(size: 13, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                            .lineLimit(1)
                        if isSelected {
                            badge("sign_center_current".localized, color: themeManager.accentColor)
                        }
                    }
                    Text(profile.applicationIdentifier.isEmpty ? profile.bundleIDPattern : profile.applicationIdentifier)
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                Menu {
                    profileMenu(profile)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(themeManager.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(themeManager.subtleFill(0.05)))
                }
            }

            HStack(spacing: 5) {
                badge(profileTypeText(profile), color: .secondary)
                if !profile.teamID.isEmpty {
                    metaChip(profile.teamID)
                }
                if let expiresAt = profile.expiresAt {
                    badge(dateText(expiresAt), color: status.color)
                }
                metaChip(String(format: "sign_center_devices".localized, profile.deviceCount))
                metaChip(String(format: "sign_center_entitlements".localized, profile.entitlementKeys?.count ?? 0))
            }

            HStack(spacing: 6) {
                Text(usageText(usage))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(themeManager.textTertiary)
                Spacer(minLength: 4)
                if matchedCertificates.isEmpty {
                    Text("sign_center_missing_cert".localized)
                        .font(.app(size: 8, weight: .semibold))
                        .foregroundStyle(ThemeManager.shared.statusWarning)
                } else {
                    Text(String(format: "sign_center_cert_count".localized, matchedCertificates.count))
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(themeManager.surfacePrimary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isSelected ? themeManager.accentColor.opacity(0.35) : themeManager.subtleFill(0.06), lineWidth: isSelected ? 0.8 : 0.5)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            SoundEffects.play(.tick)
            store.selectProfile(profile.id)
        }
        .contextMenu {
            profileMenu(profile)
        }
    }

    @ViewBuilder
    private func certificateMenu(_ certificate: SigningCertificate) -> some SwiftUI.View {
        Button {
            store.selectCertificate(certificate.id)
        } label: {
            Label("sign_select".localized, systemImage: "checkmark.circle")
        }
        Button {
            detailCertificate = certificate
        } label: {
            Label("detail_action".localized, systemImage: "info.circle")
        }
        if !teamID(for: certificate).isEmpty {
            Button {
                UIPasteboard.general.string = teamID(for: certificate)
                SoundEffects.play(.copy)
            } label: {
                Label("sign_center_copy_team".localized, systemImage: "doc.on.doc")
            }
        }
        if let profile = bestProfile(for: certificate), store.password(for: certificate) != nil {
            Button {
                checkRevocation(certificate, profile: profile)
            } label: {
                Label("sign_ocsp_check".localized, systemImage: "checkmark.seal")
            }
            .disabled(checkingID != nil)
        }
        Button {
            shareFile = ShareFile(url: store.certificateURL(for: certificate))
        } label: {
            Label("sign_center_export_cert".localized, systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(role: .destructive) {
            pendingDelete = .certificate(certificate)
        } label: {
            Label("delete".localized, systemImage: "trash")
        }
    }

    @ViewBuilder
    private func profileMenu(_ profile: SigningProfile) -> some SwiftUI.View {
        Button {
            store.selectProfile(profile.id)
        } label: {
            Label("sign_select".localized, systemImage: "checkmark.circle")
        }
        if !profile.applicationIdentifier.isEmpty {
            Button {
                UIPasteboard.general.string = profile.applicationIdentifier
                SoundEffects.play(.copy)
            } label: {
                Label("sign_center_copy_appid".localized, systemImage: "doc.on.doc")
            }
        }
        if !profile.bundleIDPattern.isEmpty {
            Button {
                UIPasteboard.general.string = profile.bundleIDPattern
                SoundEffects.play(.copy)
            } label: {
                Label("sign_center_copy_bundle".localized, systemImage: "doc.on.doc")
            }
        }
        Button {
            shareFile = ShareFile(url: store.profileURL(for: profile))
        } label: {
            Label("sign_center_export_profile".localized, systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(role: .destructive) {
            pendingDelete = .profile(profile)
        } label: {
            Label("delete".localized, systemImage: "trash")
        }
    }

    private var filteredCertificates: [SigningCertificate] {
        let items = store.certificates.filter { certificate in
            matches(certificate) && matchesFilter(status: itemStatus(certificate.expiresAt), unpaired: profiles(for: certificate).isEmpty)
        }
        switch sortOrder {
        case .recent:
            return items.sorted { $0.importedAt > $1.importedAt }
        case .expiry:
            return items.sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
        case .name:
            return items.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        case .usage:
            let usage = certificateUsageIndex
            return items.sorted { lhs, rhs in
                let left = usage[lhs.id]?.count ?? 0
                let right = usage[rhs.id]?.count ?? 0
                if left != right { return left > right }
                return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
            }
        }
    }

    private var filteredProfiles: [SigningProfile] {
        let items = store.profiles.filter { profile in
            matches(profile) && matchesFilter(status: itemStatus(profile.expiresAt), unpaired: certificates(for: profile).isEmpty)
        }
        switch sortOrder {
        case .recent:
            return items.sorted { $0.importedAt > $1.importedAt }
        case .expiry:
            return items.sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
        case .name:
            return items.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        case .usage:
            let usage = profileUsageIndex
            return items.sorted { lhs, rhs in
                let left = usage[lhs.id]?.count ?? 0
                let right = usage[rhs.id]?.count ?? 0
                if left != right { return left > right }
                return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
            }
        }
    }

    private func matches(_ certificate: SigningCertificate) -> Bool {
        let keyword = trimmedQuery
        guard !keyword.isEmpty else { return true }
        return certificate.displayName.localizedStandardContains(keyword)
            || certificate.commonName.localizedStandardContains(keyword)
            || certificate.teamID.localizedStandardContains(keyword)
            || (certificate.serialNumber ?? "").localizedStandardContains(keyword)
    }

    private func matches(_ profile: SigningProfile) -> Bool {
        let keyword = trimmedQuery
        guard !keyword.isEmpty else { return true }
        return profile.displayName.localizedStandardContains(keyword)
            || profile.applicationIdentifier.localizedStandardContains(keyword)
            || profile.bundleIDPattern.localizedStandardContains(keyword)
            || profile.teamID.localizedStandardContains(keyword)
            || profile.teamName.localizedStandardContains(keyword)
    }

    private func matchesFilter(status: ItemStatus, unpaired: Bool) -> Bool {
        switch filter {
        case .all: return true
        case .valid: return status == .valid
        case .expiring: return status == .expiring
        case .expired: return status == .expired
        case .unpaired: return unpaired
        }
    }

    private func count(for filter: Filter) -> Int {
        switch tab {
        case .certificates:
            return store.certificates.filter { certificate in
                switch filter {
                case .all: return true
                case .valid: return itemStatus(certificate.expiresAt) == .valid
                case .expiring: return itemStatus(certificate.expiresAt) == .expiring
                case .expired: return itemStatus(certificate.expiresAt) == .expired
                case .unpaired: return profiles(for: certificate).isEmpty
                }
            }.count
        case .profiles:
            return store.profiles.filter { profile in
                switch filter {
                case .all: return true
                case .valid: return itemStatus(profile.expiresAt) == .valid
                case .expiring: return itemStatus(profile.expiresAt) == .expiring
                case .expired: return itemStatus(profile.expiresAt) == .expired
                case .unpaired: return certificates(for: profile).isEmpty
                }
            }.count
        }
    }

    private var unpairedCount: Int {
        store.certificates.filter { profiles(for: $0).isEmpty }.count
            + store.profiles.filter { certificates(for: $0).isEmpty }.count
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func itemStatus(_ date: Date?) -> ItemStatus {
        guard let date else { return .unknown }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: date).day ?? 0
        if days < 0 { return .expired }
        if days <= 30 { return .expiring }
        return .valid
    }

    private func profiles(for certificate: SigningCertificate) -> [SigningProfile] {
        let fingerprint = normalizedFingerprint(certificate.fingerprint ?? "")
        return store.profiles.filter { profile in
            if let certificates = profile.certificates,
               !fingerprint.isEmpty,
               certificates.contains(where: { normalizedFingerprint($0.fingerprint ?? "") == fingerprint }) {
                return true
            }
            return !certificate.teamID.isEmpty && profile.teamID == certificate.teamID
        }
    }

    private func certificates(for profile: SigningProfile) -> [SigningCertificate] {
        let profileFingerprints = Set((profile.certificates ?? []).compactMap { certificate -> String? in
            let value = normalizedFingerprint(certificate.fingerprint ?? "")
            return value.isEmpty ? nil : value
        })
        return store.certificates.filter { certificate in
            let fingerprint = normalizedFingerprint(certificate.fingerprint ?? "")
            if !fingerprint.isEmpty, profileFingerprints.contains(fingerprint) { return true }
            return !profile.teamID.isEmpty && certificate.teamID == profile.teamID
        }
    }

    private func bestProfile(for certificate: SigningCertificate) -> SigningProfile? {
        let fingerprint = normalizedFingerprint(certificate.fingerprint ?? "")
        if !fingerprint.isEmpty,
           let matched = store.profiles.first(where: { profile in
               (profile.certificates ?? []).contains { normalizedFingerprint($0.fingerprint ?? "") == fingerprint }
           }) {
            return matched
        }
        if !certificate.teamID.isEmpty,
           let matched = store.profiles.first(where: { $0.teamID == certificate.teamID }) {
            return matched
        }
        if certificate.teamID.isEmpty, store.profiles.count == 1 {
            return store.profiles.first
        }
        return nil
    }

    private func teamID(for certificate: SigningCertificate) -> String {
        if !certificate.teamID.isEmpty { return certificate.teamID }
        return bestProfile(for: certificate)?.teamID ?? ""
    }

    private func purposeText(_ certificate: SigningCertificate) -> String {
        let lower = certificate.commonName.lowercased()
        if lower.contains("distribution") { return "sign_cert_detail_purpose_distribution".localized }
        if lower.contains("development") || lower.contains("developer") {
            return "sign_cert_detail_purpose_development".localized
        }
        return "sign_cert_detail_purpose_unknown".localized
    }

    private func profileTypeText(_ profile: SigningProfile) -> String {
        if profile.isEnterprise { return "sign_cert_detail_profile_type_enterprise".localized }
        if profileAllowsDebug(profile) { return "sign_cert_detail_profile_type_development".localized }
        let name = profile.displayName.lowercased()
        if name.contains("appstore") || name.contains("app store") {
            return "sign_cert_detail_profile_type_appstore".localized
        }
        if name.contains("adhoc") || name.contains("ad hoc") {
            return "sign_cert_detail_profile_type_adhoc".localized
        }
        if name.contains("development") || name.contains("developer") {
            return "sign_cert_detail_profile_type_development".localized
        }
        if profile.deviceCount == 0, profile.provisionsAllDevices != true {
            return "sign_cert_detail_profile_type_appstore".localized
        }
        return "sign_cert_detail_profile_type_unknown".localized
    }

    private func profileAllowsDebug(_ profile: SigningProfile) -> Bool {
        guard let data = profile.entitlementsData,
              let dictionary = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let value = dictionary["get-task-allow"] as? Bool else { return false }
        return value
    }

    private var certificateUsageIndex: [UUID: (count: Int, last: Date?)] {
        var result: [UUID: (count: Int, last: Date?)] = [:]
        for record in history.records {
            guard let id = record.certificateID else { continue }
            let current = result[id] ?? (0, nil)
            let last = current.last.map { max($0, record.date) } ?? record.date
            result[id] = (current.count + 1, last)
        }
        return result
    }

    private var profileUsageIndex: [UUID: (count: Int, last: Date?)] {
        var result: [UUID: (count: Int, last: Date?)] = [:]
        for record in history.records {
            guard let id = record.profileID else { continue }
            let current = result[id] ?? (0, nil)
            let last = current.last.map { max($0, record.date) } ?? record.date
            result[id] = (current.count + 1, last)
        }
        return result
    }

    private func usageText(_ stats: (count: Int, last: Date?)) -> String {
        guard stats.count > 0 else { return "sign_center_never_used".localized }
        let countText = String(format: "sign_center_sign_count".localized, stats.count)
        guard let last = stats.last else { return countText }
        return countText + " · " + last.formatted(date: .abbreviated, time: .omitted)
    }

    private func normalizedFingerprint(_ value: String) -> String {
        value.replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
            .uppercased()
    }

    private func badge(_ text: String, color: Color) -> some SwiftUI.View {
        Text(text)
            .font(.app(size: 8, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.10)))
    }

    private func metaChip(_ text: String) -> some SwiftUI.View {
        Text(text)
            .font(.system(size: 8, weight: .medium, design: .monospaced))
            .foregroundStyle(themeManager.textSecondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(themeManager.subtleFill(0.05)))
    }

    private func dateText(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    private func performDelete(_ item: PendingDelete) {
        SoundEffects.play(.swipe)
        switch item {
        case .certificate(let certificate):
            store.deleteCertificate(certificate)
        case .profile(let profile):
            store.deleteProfile(profile)
        }
        pendingDelete = nil
    }

    private func checkRevocation(_ certificate: SigningCertificate, profile: SigningProfile) {
        guard let password = store.password(for: certificate) else {
            AppPresenter.shared.present(alert: AppAlert(
                title: "sign_ocsp_missing".localized,
                message: "sign_ocsp_missing_message".localized
            ))
            return
        }
        checkingID = certificate.id
        SoundEffects.play(.scan)
        let certificateURL = store.certificateURL(for: certificate)
        let profileURL = store.profileURL(for: profile)
        Task {
            let result: (Int32, Date?, String?) = await withCheckedContinuation { continuation in
                Zsign.checkRevokage(
                    provisionPath: profileURL.path,
                    p12Path: certificateURL.path,
                    p12Password: password
                ) { status, date, error in
                    continuation.resume(returning: (status, date, error))
                }
            }
            await MainActor.run {
                checkingID = nil
                let dateValue = result.1.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—"
                switch result.0 {
                case 0:
                    AppPresenter.shared.present(alert: AppAlert(
                        title: "sign_ocsp_good_title".localized,
                        message: String(format: "sign_ocsp_good_message".localized, dateValue)
                    ))
                case 1:
                    AppPresenter.shared.present(alert: AppAlert(
                        title: "sign_ocsp_revoked_title".localized,
                        message: "sign_ocsp_revoked_message".localized
                    ))
                default:
                    AppPresenter.shared.present(alert: AppAlert(
                        title: "sign_ocsp_unknown_title".localized,
                        message: result.2 ?? "sign_ocsp_unknown_message".localized
                    ))
                }
            }
        }
    }
}
