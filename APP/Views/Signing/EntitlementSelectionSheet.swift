import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum SigningEntitlementsMode: String, CaseIterable, Identifiable {
    case profile
    case appDeclared
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .profile: return "sign_ent_mode_profile".localized
        case .appDeclared: return "sign_ent_mode_app".localized
        case .custom: return "sign_ent_mode_custom".localized
        }
    }

    var hint: String {
        switch self {
        case .profile: return "sign_ent_mode_profile_hint".localized
        case .appDeclared: return "sign_ent_mode_app_hint".localized
        case .custom: return "sign_ent_mode_custom_hint".localized
        }
    }
}

enum SigningEntitlementCategory: String, CaseIterable, Identifiable {
    case core
    case appGroup
    case keychain
    case push
    case network
    case web
    case icloud
    case media
    case siri
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .core: return "sig_ent_cat_core".localized
        case .appGroup: return "sig_ent_cat_app_group".localized
        case .keychain: return "sig_ent_cat_keychain".localized
        case .push: return "sig_ent_cat_push".localized
        case .network: return "sig_ent_cat_network".localized
        case .web: return "sig_ent_cat_web".localized
        case .icloud: return "sig_ent_cat_icloud".localized
        case .media: return "sig_ent_cat_media".localized
        case .siri: return "sig_ent_cat_siri".localized
        case .other: return "sig_ent_cat_other".localized
        }
    }

    var icon: String {
        switch self {
        case .core: return "app.badge.checkmark"
        case .appGroup: return "square.stack.3d.up.fill"
        case .keychain: return "key.fill"
        case .push: return "bell.badge.fill"
        case .network: return "network"
        case .web: return "link"
        case .icloud: return "icloud.fill"
        case .media: return "heart.fill"
        case .siri: return "waveform.circle.fill"
        case .other: return "puzzlepiece.extension.fill"
        }
    }

    var sortOrder: Int { Self.allCases.firstIndex(of: self) ?? 99 }
}

struct SigningEntitlementInfo {
    let title: String
    let description: String
    let category: SigningEntitlementCategory
    let isCritical: Bool
}

enum SigningEntitlementCatalog {
    static func info(for key: String, profileDescription: String?) -> SigningEntitlementInfo {
        if let known = knownInfo[key] {
            return SigningEntitlementInfo(
                title: known.title,
                description: known.description,
                category: known.category,
                isCritical: known.critical
            )
        }
        if let extended = SigningEntitlementExtendedCatalog.info(for: key) {
            return extended
        }
        let description = profileDescription?.isEmpty == false
            ? profileDescription!
            : "sig_ent_generic_desc".localized
        return SigningEntitlementInfo(
            title: humanize(key),
            description: description,
            category: SigningEntitlementExtendedCatalog.category(for: key) ?? .other,
            isCritical: false
        )
    }

    private static func humanize(_ key: String) -> String {
        let stripped = key
            .replacingOccurrences(of: "com.apple.developer.", with: "")
            .replacingOccurrences(of: "com.apple.security.", with: "")
            .replacingOccurrences(of: "com.apple.", with: "")
        let parts = stripped.split(whereSeparator: { $0 == "." || $0 == "-" || $0 == "_" })
        return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static let knownInfo: [String: (title: String, description: String, category: SigningEntitlementCategory, critical: Bool)] = [
        "application-identifier": (
            "sig_ent_app_identifier_title".localized,
            "sig_ent_app_identifier_desc".localized,
            .core, true
        ),
        "com.apple.developer.team-identifier": (
            "sig_ent_team_title".localized,
            "sig_ent_team_desc".localized,
            .core, true
        ),
        "get-task-allow": (
            "sig_ent_get_task_allow_title".localized,
            "sig_ent_get_task_allow_desc".localized,
            .core, true
        ),
        "keychain-access-groups": (
            "sig_ent_keychain_title".localized,
            "sig_ent_keychain_desc".localized,
            .keychain, true
        ),
        "com.apple.security.application-groups": (
            "sig_ent_app_group_title".localized,
            "sig_ent_app_group_desc".localized,
            .appGroup, true
        ),
        "aps-environment": (
            "sig_ent_aps_title".localized,
            "sig_ent_aps_desc".localized,
            .push, false
        ),
        "com.apple.developer.usernotifications.filtering": (
            "sig_ent_notification_filter_title".localized,
            "sig_ent_notification_filter_desc".localized,
            .push, false
        ),
        "com.apple.developer.usernotifications.communication": (
            "sig_ent_communication_notification_title".localized,
            "sig_ent_communication_notification_desc".localized,
            .push, false
        ),
        "com.apple.developer.associated-domains": (
            "sig_ent_associated_domains_title".localized,
            "sig_ent_associated_domains_desc".localized,
            .web, false
        ),
        "com.apple.developer.networking.networkextension": (
            "sig_ent_ne_title".localized,
            "sig_ent_ne_desc".localized,
            .network, false
        ),
        "com.apple.developer.networking.vpn.api": (
            "sig_ent_vpn_title".localized,
            "sig_ent_vpn_desc".localized,
            .network, false
        ),
        "com.apple.developer.devicecheck.appattest-environment": (
            "sig_ent_appattest_title".localized,
            "sig_ent_appattest_desc".localized,
            .network, false
        ),
        "com.apple.developer.icloud-container-identifiers": (
            "sig_ent_icloud_container_title".localized,
            "sig_ent_icloud_container_desc".localized,
            .icloud, false
        ),
        "com.apple.developer.ubiquity-kvstore-identifier": (
            "sig_ent_icloud_kv_title".localized,
            "sig_ent_icloud_kv_desc".localized,
            .icloud, false
        ),
        "com.apple.developer.healthkit": (
            "sig_ent_healthkit_title".localized,
            "sig_ent_healthkit_desc".localized,
            .media, false
        ),
        "com.apple.developer.homekit": (
            "sig_ent_homekit_title".localized,
            "sig_ent_homekit_desc".localized,
            .media, false
        ),
        "com.apple.developer.game-center": (
            "sig_ent_gamecenter_title".localized,
            "sig_ent_gamecenter_desc".localized,
            .media, false
        ),
        "com.apple.developer.in-app-payments": (
            "sig_ent_applepay_title".localized,
            "sig_ent_applepay_desc".localized,
            .media, false
        ),
        "com.apple.developer.pass-type-identifiers": (
            "sig_ent_wallet_title".localized,
            "sig_ent_wallet_desc".localized,
            .media, false
        ),
        "com.apple.developer.siri": (
            "sig_ent_siri_title".localized,
            "sig_ent_siri_desc".localized,
            .siri, false
        )
    ]
}

struct EntitlementSelectionSheet: View {
    let profile: SigningProfile
    @Binding var selectedKeys: Set<String>
    let requiredKeys: Set<String>
    let requiredKeysKnown: Bool
    @Binding var mode: SigningEntitlementsMode

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) var themeManager
    @State private var search = ""
    @State private var showImporter = false
    @State private var importedMissingCount = 0
    @State private var shareFile: ShareFile?
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    private var keys: [String] { profile.entitlementKeys ?? [] }
    private var descriptions: [String: String] { profile.entitlementDescriptions ?? [:] }
    private static var parsedValuesCache: [String: [String: Any]] = [:]

    private var values: [String: Any] {
        guard let data = profile.entitlementsData else { return [:] }
        let cacheKey = "\(profile.id)-\(data.count)"
        if let cached = Self.parsedValuesCache[cacheKey] { return cached }
        let dictionary = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]) ?? [:]
        Self.parsedValuesCache[cacheKey] = dictionary
        return dictionary
    }

    private var items: [EntitlementRow] {
        keys.map { key in
            let info = SigningEntitlementCatalog.info(for: key, profileDescription: descriptions[key])
            return EntitlementRow(
                key: key,
                info: info,
                value: valueText(for: key)
            )
        }
    }

    private var filteredItems: [EntitlementRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return items }
        return items.filter { item in
            item.key.lowercased().contains(query)
                || item.info.title.lowercased().contains(query)
                || item.info.description.lowercased().contains(query)
                || item.value.lowercased().contains(query)
        }
    }

    private var groupedItems: [(category: SigningEntitlementCategory, items: [EntitlementRow])] {
        let grouped = Dictionary(grouping: filteredItems, by: { $0.info.category })
        return grouped
            .map { (category: $0.key, items: $0.value.sorted { $0.info.title.localizedStandardCompare($1.info.title) == .orderedAscending }) }
            .sorted { $0.category.sortOrder < $1.category.sortOrder }
    }

    var embeddedInStack: Bool = false

    var body: some View {
        Group {
            if embeddedInStack {
                listContent
            } else {
                NavigationView { listContent }
                    .navigationViewStyle(.stack)
            }
        }
        .onAppear {
            selectedKeys = selectedKeys.intersection(Set(keys))
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.propertyList, .xml, .json, .data],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .sheet(item: $shareFile) { file in
            ActivityView(items: [file.url])
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("ok".localized, role: .cancel) { }
        } message: {
            Text(alertMessage)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var listContent: some View {
        List {
                Section {
                    header
                        .listRowBackground(Color.clear)
                    Picker("sign_ent_mode".localized, selection: $mode) {
                        ForEach(SigningEntitlementsMode.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    Text(mode.hint)
                        .font(.app(size: 9))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                    if mode != .custom {
                        Text("sign_ent_mode_custom_note".localized)
                            .font(.app(size: 8.5))
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                            .fixedSize(horizontal: false, vertical: true)
                            .listRowBackground(Color.clear)
                    }

                    HStack(spacing: 10) {
                        Button {
                            showImporter = true
                        } label: {
                            Label("sign_ent_import".localized, systemImage: "square.and.arrow.down")
                                .font(.app(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(themeManager.accentForeground)

                        Button {
                            exportEntitlements()
                        } label: {
                            Label("sign_ent_export".localized, systemImage: "square.and.arrow.up")
                                .font(.app(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(themeManager.textSecondary)

                        Spacer()
                    }
                    .listRowBackground(Color.clear)

                    if importedMissingCount > 0 {
                        Text(String(format: "sign_ent_import_missing".localized, importedMissingCount))
                            .font(.app(size: 8.5))
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                            .fixedSize(horizontal: false, vertical: true)
                            .listRowBackground(Color.clear)
                    }
                }

                if keys.isEmpty {
                    Text("sign_entitlements_empty".localized)
                        .font(.app(size: 12))
                        .foregroundStyle(themeManager.textSecondary)
                        .listRowBackground(Color.clear)
                } else if filteredItems.isEmpty {
                    Text("sign_entitlements_no_search".localized)
                        .font(.app(size: 12))
                        .foregroundStyle(themeManager.textSecondary)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(groupedItems, id: \.category) { group in
                        Section {
                            ForEach(group.items) { item in
                                entitlementRow(item)
                                    .listRowBackground(Color.clear)
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Image(systemName: group.category.icon)
                                    .font(.system(size: 10, weight: .semibold))
                                Text(group.category.title)
                                    .font(.app(size: 11, weight: .bold))
                                Spacer()
                                Text("\(group.items.count)")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                            }
                            .foregroundStyle(themeManager.textSecondary)
                        }
                    }
                }

                Section {
                    Text("sign_entitlements_warning".localized)
                        .font(.app(size: 10))
                        .foregroundStyle(ThemeManager.shared.statusWarning)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                    Text("sign_entitlements_app_group_hint".localized)
                        .font(.app(size: 9.5))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .listRowBackground(Color.clear)
            .glassListBackground()
            .searchable(text: $search, prompt: "sign_entitlements_search".localized)
            .navigationTitle("sign_entitlements_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("back".localized) { dismiss() }
                        .font(.app(size: 14, weight: .semibold))
                }
            }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(themeManager.accentColor.opacity(0.12))
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.displayName)
                        .font(.app(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(profile.applicationIdentifier.isEmpty ? profile.bundleIDPattern : profile.applicationIdentifier)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text(String(format: "sign_entitlements_count".localized, selectedKeys.count, keys.count))
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
            }

            HStack(spacing: 9) {
                Button {
                    selectedKeys = Set(keys)
                } label: {
                    Label("sign_entitlements_select_all".localized, systemImage: "checkmark.circle")
                        .font(.app(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(themeManager.accentForeground)

                Button {
                    selectedKeys.removeAll()
                } label: {
                    Label("sign_entitlements_clear".localized, systemImage: "circle")
                        .font(.app(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(themeManager.textSecondary)

                Spacer()

                Button {
                    selectedKeys = Set(items.filter { $0.info.isCritical }.map(\.key))
                } label: {
                    Text("sign_entitlements_critical_only".localized)
                        .font(.app(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(ThemeManager.shared.statusWarning)
            }

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("sign_entitlements_source_title".localized)
                        .font(.app(size: 9.5, weight: .semibold))
                    Text("sign_entitlements_source_note".localized)
                        .font(.app(size: 9))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !requiredKeysKnown {
                        Text("sign_entitlements_unknown_required".localized)
                            .font(.app(size: 8.5))
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                    }
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.cyan.opacity(0.05))
            )

            Text("sign_entitlements_detail_hint".localized)
                .font(.app(size: 9.5))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 3)
    }

    private func entitlementRow(_ item: EntitlementRow) -> some View {
        Toggle(isOn: binding(for: item.key)) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(item.info.title)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.textPrimary)
                    if item.info.isCritical {
                        Text("sign_entitlements_critical".localized)
                            .font(.app(size: 7, weight: .bold))
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(ThemeManager.shared.statusWarning.opacity(0.12)))
                    }
                    if requiredKeysKnown {
                        if requiredKeys.contains(item.key) {
                            Text("sign_entitlements_app_required".localized)
                                .font(.app(size: 7, weight: .bold))
                                .foregroundStyle(ThemeManager.shared.statusSuccess)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(ThemeManager.shared.statusSuccess.opacity(0.12)))
                        } else {
                            Text("sign_entitlements_profile_only".localized)
                                .font(.app(size: 7, weight: .bold))
                                .foregroundStyle(themeManager.textSecondary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(themeManager.subtleFill(0.06)))
                        }
                    }
                    Spacer(minLength: 0)
                }

                Text(item.key)
                    .font(.system(size: 8.5, design: .monospaced))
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
                        .foregroundStyle(.primary.opacity(0.8))
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .padding(.trailing, 20)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(themeManager.subtleFill(0.04))
                        )
                        .overlay(alignment: .topTrailing) {
                            Button {
                                UIPasteboard.general.string = "\(item.key) = \(item.value)"
                                SoundEffects.play(.copy)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(themeManager.textSecondary)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .padding(3)
                        }
                }
            }
            .padding(.vertical, 3)
        }
        .tint(themeManager.accentColor)
    }

    private func valueText(for key: String) -> String {
        guard let value = values[key] else { return "" }
        return SigningEntitlementFormatter.text(for: value)
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let dictionary: [String: Any]
                if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    dictionary = plist
                } else if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    dictionary = json
                } else {
                    throw SigningStoreError.invalidProfile
                }
                let profileKeys = Set(keys)
                let importedKeys = Set(dictionary.keys)
                let applicable = importedKeys.intersection(profileKeys)
                selectedKeys = applicable
                mode = .custom
                importedMissingCount = importedKeys.subtracting(profileKeys).count
                if applicable.isEmpty {
                    alertTitle = "sign_ent_import_failed".localized
                    alertMessage = "sign_ent_import_empty".localized
                    showAlert = true
                }
            } catch {
                alertTitle = "sign_ent_import_failed".localized
                alertMessage = error.localizedDescription
                showAlert = true
            }
        case .failure(let error):
            alertTitle = "sign_ent_import_failed".localized
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func exportEntitlements() {
        let chosen = selectedKeys.isEmpty ? Set(keys) : selectedKeys
        var dictionary: [String: Any] = [:]
        for key in keys where chosen.contains(key) {
            if let value = values[key] {
                dictionary[key] = value
            }
        }
        guard !dictionary.isEmpty else {
            alertTitle = "sign_ent_export_failed".localized
            alertMessage = "sign_ent_export_empty".localized
            showAlert = true
            return
        }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("entitlements-\(UUID().uuidString).plist")
            try data.write(to: url, options: .atomic)
            shareFile = ShareFile(url: url)
        } catch {
            alertTitle = "sign_ent_export_failed".localized
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func binding(for key: String) -> Binding<Bool> {
        Binding(
            get: { selectedKeys.contains(key) },
            set: { newValue in
                if newValue {
                    selectedKeys.insert(key)
                } else {
                    selectedKeys.remove(key)
                }
            }
        )
    }
}

private struct EntitlementRow: Identifiable {
    let key: String
    let info: SigningEntitlementInfo
    let value: String
    var id: String { key }
}
