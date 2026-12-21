import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Combine
import ZsignSwift

struct ExtensionCredentialChoice: Hashable {
    var certificateID: UUID?
    var profileID: UUID?
}

struct SignView: SwiftUI.View {
    private static let scrollTopAnchor = "signing.scroll.top"
    private static let scrollBottomAnchor = "signing.scroll.bottom"

    @Environment(ThemeManager.self) var themeManager
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager
    @StateObject private var store = SigningStore.shared
    @StateObject private var session = SigningSession()
    @StateObject private var downloads = UnifiedDownloadManager.shared
    @ObservedObject private var historyStore = SigningHistoryStore.shared
    @State private var scrollTracker = ScrollVelocityTracker()

    @ObservedObject private var handoff = SigningHandoff.shared
    @State private var selectedIPA: SigningIPAInfo?
    @State private var selectedIPAIcon: UIImage?
    @State private var bundleID = ""
    @State private var displayName = ""
    @State private var version = ""
    @State private var removeProvision = false
    @State private var removeWatchApp = false
    @State private var removeUncoveredExtensions = false
    @State private var useTargetProfiles = false
    @State private var extensionChoices: [String: ExtensionCredentialChoice] = [:]
    @State private var showExtensionCredentials = false
    @State private var autoInstallAfterSign = true
    @State private var didAutoInstall = false
    @State private var didSeedDefaultInjection = false
    @State private var isLoadingIPA = false
    @State private var showAdvancedSettings = false
    @State private var isSigningConsoleCollapsed = false
    @Namespace private var consoleMorphNS
    @State private var selectedEntitlementKeys: Set<String> = []
    @State private var entitlementsReady = false
    @State private var entitlementsMode: SigningEntitlementsMode = .profile
    @State private var isolateKeychain = false
    @State private var dropUnsignableEntitlements = false
    @State private var removeICloudEntitlements = false
    @State private var keepGetTaskAllow = false
    @State private var increasedMemoryLimit = false
    @State private var showCertificateDetail = false
    @State private var showEntitlements = false
    @State private var injections: [SigningInjection] = []
    @State private var customization = SigningCustomization()
    @State private var showDylibImporter = false
    @State private var showFrameworkImporter = false
    @State private var showIconImporter = false
    @State private var showInjectionMenu = false
    @State private var showIdentityImportMenu = false
    @State private var ocspChecking = false
    @State private var targets: [SigningTarget] = []
    @State private var targetEditingInjectionID: UUID?
    @State private var showTargetSheet = false
    @State private var showDeviceSheet = false
    @State private var showIPAAnalysis = false
    @State private var showCredentialsCenter = false
    @State private var pendingSigningMetadata: PendingSigningMetadata?
    @State private var pendingRefreshRecord: SigningHistoryRecord?
    @AppStorage("signingDeviceUDID") private var deviceUDID = ""
    @State private var autoFilledDeviceUDID = ""
    @AppStorage("signingUDIDServiceURL") private var udidServiceURL = "https://udid.my/"

    @State private var showCertificateImporter = false
    @State private var showProfileImporter = false
    @State private var pendingCertificateQueue: [URL] = []
    @State private var showIPAImporter = false
    @State private var showIPAPicker = false
    @State private var showCertificateSheet = false
    @State private var pendingCertificateData: Data?
    @State private var pendingCertificateName = ""

    @State private var shareFile: ShareFile?
    @State private var isInstalling = false
    @State private var tasks = TaskBag()

    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color { themeManager.accentColor }
    private var certificate: SigningCertificate? { store.selectedCertificate }
    private var profile: SigningProfile? { store.selectedProfile }
    private var certificatePassword: String? {
        guard let certificate else { return nil }
        return store.password(for: certificate)
    }

    private var trimmedBundleID: String { bundleID.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var signingEntitlementsPlist: Data? {
        guard let profile,
              let data = profile.entitlementsData,
              let dictionary = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }

        let requiredKeys = selectedIPA?.requiredEntitlementKeys ?? []
        let baseKeys: Set<String>
        switch entitlementsMode {
        case .profile:
            baseKeys = Set(dictionary.keys)
        case .appDeclared:
            guard !requiredKeys.isEmpty else { return nil }
            baseKeys = requiredKeys.intersection(dictionary.keys)
        case .custom:
            guard entitlementsReady else { return nil }
            baseKeys = selectedEntitlementKeys.intersection(dictionary.keys)
        }

        if entitlementsMode == .profile
            && !isolateKeychain
            && !dropUnsignableEntitlements
            && !removeICloudEntitlements
            && !keepGetTaskAllow
            && !increasedMemoryLimit {
            return nil
        }

        var filtered = dictionary.filter { baseKeys.contains($0.key) }

        if isolateKeychain,
           filtered["keychain-access-groups"] != nil,
           let keychain = dictionary["keychain-access-groups"] as? [String],
           !keychain.isEmpty {
            let team = profile.teamID
            let bundle = trimmedBundleID.isEmpty ? (selectedIPA?.bundleIdentifier ?? "") : trimmedBundleID
            if !team.isEmpty, !bundle.isEmpty {
                filtered["keychain-access-groups"] = ["\(team).\(bundle)"]
            }
        }

        if dropUnsignableEntitlements {
            filtered.removeValue(forKey: "com.apple.token")
            filtered.removeValue(forKey: "beta-reports-active")
        }

        if removeICloudEntitlements {
            filtered = filtered.filter { key, _ in
                !key.hasPrefix("com.apple.developer.icloud") &&
                !key.hasPrefix("com.apple.developer.ubiquity")
            }
        }

        if keepGetTaskAllow,
           let allowed = dictionary["get-task-allow"] as? Bool,
           allowed {
            filtered["get-task-allow"] = true
        }

        if increasedMemoryLimit {
            filtered["com.apple.developer.kernel.increased-memory-limit"] = true
        }

        for key in ["com.apple.developer.icloud-container-identifiers",
                    "com.apple.developer.icloud-container-development-container-identifiers",
                    "com.apple.developer.ubiquity-container-identifiers"] where (filtered[key] as? [Any])?.isEmpty == true {
            filtered.removeValue(forKey: key)
        }

        if filtered.isEmpty {
            if entitlementsMode == .custom {
                return try? PropertyListSerialization.data(fromPropertyList: [String: Any](), format: .xml, options: 0)
            }
            return nil
        }
        return try? PropertyListSerialization.data(fromPropertyList: filtered, format: .xml, options: 0)
    }

    private func resetEntitlementSelection() {
        selectedEntitlementKeys = Set(profile?.entitlementKeys ?? [])
        entitlementsReady = profile != nil
    }

    private func autofillDeviceUDIDIfNeeded() {
        guard let profile,
              profile.provisionsAllDevices != true,
              !profile.isEnterprise,
              let devices = profile.provisionedDevices,
              devices.count == 1,
              let only = devices.first,
              !only.isEmpty else {
            return
        }
        let current = deviceUDID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard current.isEmpty || current.caseInsensitiveCompare(autoFilledDeviceUDID) == .orderedSame else {
            return
        }
        deviceUDID = only
        autoFilledDeviceUDID = only
    }
    private var trimmedDisplayName: String { displayName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedVersion: String { version.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var validationIssues: [SigningIssue] {
        guard certificate != nil, profile != nil else { return [] }
        var issues: [SigningIssue] = []
        if trimmedBundleID.isEmpty {
            issues.append(SigningIssue(text: "sign_bundle_id_required".localized, isError: true))
        }
        if let selectedIPA, selectedIPA.isEncrypted {
            issues.append(SigningIssue(text: "sign_ipa_encrypted".localized, isError: true))
        }
        if trimmedBundleID == Bundle.main.bundleIdentifier,
           injections.contains(where: { $0.name == "内购破解.dylib" }) {
            issues.append(SigningIssue(text: "sign_self_injection_warning".localized, isError: false))
        }
        if !trimmedBundleID.isEmpty, trimmedBundleID == Bundle.main.bundleIdentifier {
            issues.append(SigningIssue(text: "sign_self_bundle_warning".localized, isError: false))
        }
        if let certificate {
            if let expiresAt = certificate.expiresAt, expiresAt < Date() {
                issues.append(SigningIssue(text: "sign_cert_expired".localized, isError: true))
            }
            if certificatePassword == nil {
                issues.append(SigningIssue(text: "sign_cert_password_missing".localized, isError: true))
            }
        }
        if let profile {
            if let expiresAt = profile.expiresAt, expiresAt < Date() {
                issues.append(SigningIssue(text: "sign_profile_expired".localized, isError: true))
            }
            if !profile.bundleIDPattern.isEmpty, !profile.covers(bundleID: targetAppBundleID) {
                issues.append(SigningIssue(text: String(format: "sign_profile_fallback_warning".localized, profile.bundleIDPattern), isError: false))
            }
            if let certificate,
               !certificate.teamID.isEmpty,
               !profile.teamID.isEmpty,
               certificate.teamID != profile.teamID {
                issues.append(SigningIssue(text: "sign_team_mismatch_warning".localized, isError: false))
            }
            let needsICloud = selectedIPA?.requiredEntitlementKeys.contains {
                $0.hasPrefix("com.apple.developer.icloud") || $0.hasPrefix("com.apple.developer.ubiquity")
            } ?? false
            if needsICloud,
               let data = profile.entitlementsData,
               let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               (dict["com.apple.developer.icloud-container-identifiers"] as? [Any])?.isEmpty != false {
                issues.append(SigningIssue(text: "sign_icloud_container_missing_warning".localized, isError: false))
            }
            if !uncoveredExtensionTargets.isEmpty {
                let names = uncoveredExtensionTargets.map(\.displayName).joined(separator: ", ")
                issues.append(SigningIssue(text: String(format: "sign_target_profile_warning".localized, names), isError: false))
            }
            let trimmedUDID = deviceUDID.trimmingCharacters(in: .whitespacesAndNewlines)
            let profileDevices = profile.provisionedDevices ?? []
            let allDevices = profile.provisionsAllDevices == true || profile.isEnterprise
            if !trimmedUDID.isEmpty,
               !allDevices,
               !profileDevices.isEmpty,
               !profileDevices.contains(where: { $0.caseInsensitiveCompare(trimmedUDID) == .orderedSame }) {
                issues.append(SigningIssue(text: "sign_device_not_in_profile".localized, isError: true))
            } else if trimmedUDID.isEmpty, !allDevices, !profileDevices.isEmpty {
                issues.append(SigningIssue(text: "sign_device_unknown".localized, isError: false))
            }
            if !trimmedUDID.isEmpty, !SigningDeviceUDID.isValid(trimmedUDID) {
                issues.append(SigningIssue(text: "sign_device_invalid".localized, isError: true))
            }
        }
        if removeProvision {
            issues.append(SigningIssue(text: "sign_remove_provision_warning".localized, isError: false))
        }
        if entitlementsMode == .appDeclared,
           selectedIPA?.requiredEntitlementKeys.isEmpty ?? true {
            issues.append(SigningIssue(text: "sign_ent_app_required_unknown".localized, isError: false))
        }
        if entitlementsMode == .custom && selectedEntitlementKeys.isEmpty {
            issues.append(SigningIssue(text: "sign_ent_custom_empty".localized, isError: false))
        }
        if isolateKeychain,
           let profile,
           (profile.entitlementKeys ?? []).contains("keychain-access-groups") == false {
            issues.append(SigningIssue(text: "sign_ent_no_keychain".localized, isError: false))
        }
        if increasedMemoryLimit,
           let profile,
           (profile.entitlementKeys ?? []).contains("com.apple.developer.kernel.increased-memory-limit") == false {
            issues.append(SigningIssue(text: "sign_ent_increased_memory_unauthorized".localized, isError: false))
        }
        return issues
    }

    private var hasBlockingIssues: Bool {
        validationIssues.contains { $0.isError }
    }

    private var canSign: Bool {
        certificate != nil && profile != nil && selectedIPA != nil && certificatePassword != nil && !hasBlockingIssues && !session.isRunning
    }

    private var signingFormStack: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 20) {
            SigningWizardStep(
                title: "sign_choose_ipa".localized,
                status: selectedIPA == nil ? "sign_choose_ipa".localized : "download_completed".localized,
                isReady: selectedIPA != nil
            ) {
                wizardIPAContent
            }

            advancedSettingsButton

            SigningWizardStep(
                title: "sign_pane_plugins".localized,
                status: "\(injections.count)",
                isReady: !injections.isEmpty
            ) {
                VStack(spacing: 10) {
                    extensionCardView
                    if !injections.isEmpty {
                        Button {
                            SoundEffects.play(.pop)
                            showInjectionMenu = true
                        } label: {
                            Text("sign_injection_add".localized)
                                .font(.app(size: 11, weight: .semibold))
                                .foregroundStyle(themeManager.accentForeground)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(accent.opacity(0.12))
                                )
                        }
                        .buttonStyle(ScaleButtonStyle())
                    }
                }
            }

            SigningWizardStep(
                title: "sign_step_sign".localized,
                status: session.outcome == .completed
                    ? "download_completed".localized
                    : (session.isRunning ? "sign_running".localized : (canSign ? "sign_now".localized : hintText)),
                isReady: session.outcome == .completed
            ) {
                VStack(spacing: 12) {
                    if certificate == nil || profile == nil {
                        Button {
                            SoundEffects.play(.tap)
                            showAdvancedSettings = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "person.badge.key.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("sign_cert_in_advanced".localized)
                                    .font(.app(size: 10.5, weight: .medium))
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .liquidGlassActionRounded(cornerRadius: 12)
                        }
                        .buttonStyle(ScaleButtonStyle())
                    }

                    signActionView

                    if session.outcome == .completed {
                        Button {
                            session.resetForReuse()
                            SoundEffects.play(.dismiss)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("sign_start_over".localized)
                                    .font(.app(size: 11, weight: .medium))
                            }
                            .foregroundStyle(themeManager.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }

                    signingSessionStack
                }
            }

            historyCardView
            }
        .frame(maxWidth: 560, alignment: .leading)
    }

    private var wizardIPAContent: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 10) {
            if let ipa = selectedIPA {
                HStack(spacing: 10) {
                    ZStack {
                        if let selectedIPAIcon {
                            Image(uiImage: selectedIPAIcon)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "shippingbox.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(themeManager.accentForeground)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(accent.opacity(0.10))
                    )
                    .animation(.easeOut(duration: 0.15), value: selectedIPAIcon)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(ipa.displayName)
                            .font(.app(size: 12.5, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                            .lineLimit(1)
                        Text(ipa.bundleIdentifier)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(themeManager.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("v\(ipa.version)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(themeManager.textSecondary)
                    }

                    Spacer(minLength: 4)
                }

                HStack(spacing: 8) {
                    Button {
                        SoundEffects.play(.pop)
                        showIPAPicker = true
                    } label: {
                        Text("sign_choose_ipa".localized)
                            .font(.app(size: 10.5, weight: .semibold))
                            .foregroundStyle(themeManager.accentForeground)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(accent.opacity(0.12)))
                    }
                    .buttonStyle(ScaleButtonStyle())

                    Button {
                        SoundEffects.play(.pop)
                        showIPAAnalysis = true
                    } label: {
                        Text("detail_action".localized)
                            .font(.app(size: 10.5, weight: .semibold))
                            .foregroundStyle(themeManager.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(themeManager.fillTertiary))
                    }
                    .buttonStyle(ScaleButtonStyle())

                    Spacer(minLength: 0)
                }
            } else {
                Button {
                    SoundEffects.play(.pop)
                    showIPAPicker = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(themeManager.textSecondary)
                        Text("sign_choose_ipa".localized)
                            .font(.app(size: 12, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(themeManager.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
            }
        }
        .padding(12)
        .liquidGlassSurface(cornerRadius: AppCorner.r(16), clear: true, live: true)
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .strokeBorder(themeManager.subtleFill(0.06), lineWidth: 0.5)
        )
        .onAppear(perform: loadSelectedIPAIcon)
        .onChange(of: selectedIPA?.url) { _, _ in loadSelectedIPAIcon() }
    }

    private func loadSelectedIPAIcon() {
        guard let url = selectedIPA?.url else {
            selectedIPAIcon = nil
            return
        }
        if let cached = SigningHistoryIconStore.shared.cachedImage(for: url) {
            selectedIPAIcon = cached
            return
        }
        SigningHistoryIconStore.shared.image(for: url) { image in
            selectedIPAIcon = image
        }
    }

    private var advancedSettingsButton: some SwiftUI.View {
        Button {
            SoundEffects.play(.tap)
            showAdvancedSettings = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                Text("sign_config_group_advanced".localized)
                    .font(.app(size: 12.5, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(themeManager.textSecondary)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .liquidGlassActionRounded(cornerRadius: 16)
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private var configureSection: some SwiftUI.View {
        configCardView
    }

    private var ipaCardView: some SwiftUI.View {
        SigningIPACard(
            selectedIPA: selectedIPA,
            isLoading: isLoadingIPA,
            accent: accent,
            colorScheme: colorScheme,
            onPick: { showIPAPicker = true },
            onImportFiles: { showIPAImporter = true },
            onClear: {
                selectedIPA = nil
                bundleID = ""
                extensionChoices = [:]
                displayName = ""
                version = ""
            },
            onAnalyze: {
                SoundEffects.play(.pop)
                showIPAAnalysis = true
            }
        )
    }

    private var signingSessionStack: some SwiftUI.View {
        Group {
            if session.isActive {
                if isSigningConsoleCollapsed {
                    collapsedSigningConsoleBar
                        .transition(.opacity)
                } else {
                    SigningConsoleView(
                        session: session,
                        certificateName: certificate?.commonName ?? "—",
                        profileName: profile?.displayName ?? "—",
                        onCancel: { session.cancel() },
                        onShare: { shareOutput() },
                        onInstall: { installOutput() },
                        onCollapse: {
                            withAnimation(AppMotion.gentle) {
                                isSigningConsoleCollapsed = true
                            }
                        },
                        morphNamespace: consoleMorphNS
                    )
                    .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
                }
            }
        }
        .onChange(of: session.isActive) { _, active in
            if active { isSigningConsoleCollapsed = false }
        }
    }

    private var collapsedSigningConsoleBar: some SwiftUI.View {
        Button {
            SoundEffects.play(.bloom)
            withAnimation(AppMotion.gentle) {
                isSigningConsoleCollapsed = false
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: session.outcome == .completed ? "checkmark.shield.fill" : "signature")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(session.outcome == .completed ? ThemeManager.shared.statusSuccess : accent)

                Text("sign_console_title".localized)
                    .font(.app(size: 11, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                    .morph(id: "console.title", in: consoleMorphNS)

                Text(session.phase.title)
                    .font(.app(size: 10, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)
                    .morph(id: "console.status", in: consoleMorphNS)

                Spacer(minLength: 4)

                Text("\(Int(session.progress * 100))%")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
                    .morph(id: "console.percent", in: consoleMorphNS)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(themeManager.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(themeManager.subtleFill(colorScheme == .dark ? 0.07 : 0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
    }

    var body: some SwiftUI.View { signingPage }

    private var signingPageContent: some SwiftUI.View {
        ZStack {
            LiquidGlassBackdrop()
                .environment(themeManager)
                .ignoresSafeArea()

            GeometryReader { viewport in
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            Color.clear
                                .frame(height: 1)
                                .id(Self.scrollTopAnchor)

                            signingFormStack
                                .padding(.horizontal, 16)
                                .frame(maxWidth: .infinity)
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: max(0, viewport.size.height - bottomContentPadding - 16),
                                    alignment: .center
                                )

                            Color.clear
                                .frame(height: bottomContentPadding)
                                .id(Self.scrollBottomAnchor)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .coordinateSpace(name: "signingScroll")
                    .glassScrollEdge()
                    .modifier(ScrollOffsetObserver(tracker: scrollTracker))
                    .safeAreaInset(edge: .top, spacing: 0) {
                        GlassNavigationHeader(title: "")
                            .glassTopBackground()
                    }
                }
            }
        }
        .modifier(FastScrollEnvironment(tracker: scrollTracker))
        .navigationTitle("tab_sign".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var bottomContentPadding: CGFloat { 110 }

    private var signingPageImportSheets: some SwiftUI.View {
        signingPageContent
            .sheet(isPresented: $showCertificateImporter) {
                DocumentPicker(types: [.item], allowsMultipleSelection: true) { urls in
                    showCertificateImporter = false
                    handleIdentityImport(urls)
                }
            }
            .sheet(isPresented: $showProfileImporter) {
                DocumentPicker(types: [.item], allowsMultipleSelection: true) { urls in
                    showProfileImporter = false
                    handleIdentityImport(urls)
                }
            }
            .onAppear { consumeSigningHandoff() }
            .onChange(of: handoff.pendingIPA) { consumeSigningHandoff() }
            .sheet(isPresented: $showIPAImporter) {
                DocumentPicker(types: [.item]) { urls in
                    showIPAImporter = false
                    if let url = urls.first { handlePickedIPA(url) }
                }
            }
            .sheet(isPresented: $showDylibImporter) {
                DocumentPicker(types: [.item], allowsMultipleSelection: true) { urls in
                    showDylibImporter = false
                    handleDylibImport(.success(urls))
                }
            }
            .sheet(isPresented: $showIconImporter) {
                DocumentPicker(types: [.image]) { urls in
                    showIconImporter = false
                    handleIconImport(urls)
                }
            }
            .fileImporter(isPresented: $showFrameworkImporter, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
                handleFrameworkImport(result)
            }
    }

    private var signingPageSheets: some SwiftUI.View {
        signingPageImportSheets
            .sheet(isPresented: $showCertificateSheet, onDismiss: {
            pendingCertificateData = nil
            pendingCertificateName = ""
            advanceCertificateQueue()
        }) {
            if let data = pendingCertificateData {
                CertificateImportSheet(fileName: pendingCertificateName) { password, name in
                    _ = try store.importCertificate(
                        data: data,
                        originalFileName: pendingCertificateName,
                        password: password,
                        displayName: name
                    )
                    SoundEffects.play(.rise)
                }
                .environment(themeManager)
            }
        }
        .sheet(isPresented: $showIPAPicker) {
            SigningIPAPickerSheet(
                onPick: { url in applyIPA(url) },
                onImportFile: {
                    showIPAPicker = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        showIPAImporter = true
                    }
                }
            )
            .environment(themeManager)
        }
        .sheet(item: $shareFile) { file in
            ActivityView(items: [file.url])
        }
        .sheet(isPresented: $showIPAAnalysis) {
            if let selectedIPA {
                IPADetailsView(
                    ipaURL: selectedIPA.url,
                    appName: selectedIPA.displayName
                )
                .environment(themeManager)
            }
        }
        .sheet(isPresented: $showCredentialsCenter) {
            SigningCredentialsCenterView(
                onImportCertificate: {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        showCertificateImporter = true
                    }
                },
                onImportProfile: {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        showProfileImporter = true
                    }
                }
            )
            .environment(themeManager)
        }
        .sheet(isPresented: $showAdvancedSettings, onDismiss: {
            showCertificateDetail = false
            showEntitlements = false
            showDeviceSheet = false
        }) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 14) {
                        identityCardView
                        configureSection
                    }
                    .padding(16)
                }
                .navigationTitle("sign_config_group_advanced".localized)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("back".localized) { showAdvancedSettings = false }
                    }
                }
                // 交互修复：三级页改为栈内 push 链，不再 sheet 串联 + 0.1s sleep
                .navigationDestination(isPresented: $showCertificateDetail) {
                    if let certificate {
                        CertificateDetailSheet(
                            certificate: certificate,
                            profile: profile,
                            onShowEntitlements: { showEntitlements = true },
                            currentDeviceUDID: deviceUDID,
                            embeddedInStack: true
                        )
                        .environment(themeManager)
                    }
                }
                .navigationDestination(isPresented: $showEntitlements) {
                    if let profile {
                        EntitlementSelectionSheet(
                            profile: profile,
                            selectedKeys: $selectedEntitlementKeys,
                            requiredKeys: selectedIPA?.requiredEntitlementKeys ?? [],
                            requiredKeysKnown: selectedIPA?.hasOriginalProfile ?? false,
                            mode: $entitlementsMode,
                            embeddedInStack: true
                        )
                        .environment(themeManager)
                    }
                }
                .navigationDestination(isPresented: $showDeviceSheet) {
                    SigningDeviceUDIDSheet(
                        deviceUDID: $deviceUDID,
                        serviceURL: $udidServiceURL,
                        profile: profile,
                        embeddedInStack: true
                    )
                    .environment(themeManager)
                }
                .environment(themeManager)
                .environmentObject(tabBarStyleManager)
            }
        }
        .sheet(isPresented: $showTargetSheet) {
            SigningTargetSelectionSheet(
                targets: availableTargets,
                selected: targetBinding,
                profiles: store.profiles,
                mainProfile: profile
            )
                .environment(themeManager)
        }
        .sheet(isPresented: $showExtensionCredentials) {
            ExtensionCredentialsSheet(
                targets: availableTargets.filter { $0.kind != .main },
                certificates: store.certificates,
                profiles: store.profiles,
                mainCertificate: certificate,
                mainProfile: profile,
                oldMainID: originalAppBundleID,
                newMainID: targetAppBundleID,
                usesCustomMainID: extensionIDOverrideActive,
                hasPassword: { store.password(for: $0) != nil },
                choices: $extensionChoices
            )
            .environment(themeManager)
        }
        .onAppear {
            resetEntitlementSelection()
            autofillDeviceUDIDIfNeeded()
            seedDefaultInjectionIfNeeded()
            if ProcessInfo.processInfo.arguments.contains("-openCredentialsCenter") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    showCredentialsCenter = true
                }
            }
        }
        .onChange(of: removeWatchApp) {
            normalizeInjectionTargets()
        }
        .onChange(of: session.outcome) { _, newValue in
            guard newValue == .completed else { return }
            recordSigningResult()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                attemptAutoInstall()
            }
        }
        .onChange(of: profile?.id) {
            resetEntitlementSelection()
            autofillDeviceUDIDIfNeeded()
        }
        .overlay {
            signingMenuOverlayContent
                .animation(AppMotion.gentle, value: showInjectionMenu)
                .animation(AppMotion.gentle, value: showIdentityImportMenu)
        }
    }

    private var signingPage: some SwiftUI.View {
        signingPageSheets
    }

    @ViewBuilder
    private var signingMenuOverlayContent: some SwiftUI.View {
        if showInjectionMenu {
                CenteredChoicePopup(
                    title: "sign_injection_add".localized,
                    subtitle: "sign_injection_add_hint".localized,
                    onDismiss: { showInjectionMenu = false }
                ) {
                    CenteredChoiceRow(
                        icon: "link",
                        title: "sign_injection_dylib".localized,
                        subtitle: "sign_injection_dylib_hint".localized,
                        tint: accent
                    ) {
                        showInjectionMenu = false
                        showDylibImporter = true
                    }
                    CenteredChoiceRow(
                        icon: "shippingbox.fill",
                        title: "sign_injection_framework".localized,
                        subtitle: "sign_injection_framework_hint".localized,
                        tint: .cyan
                    ) {
                        showInjectionMenu = false
                        showFrameworkImporter = true
                    }
                }
                .zIndex(20)
            }
            if showIdentityImportMenu {
                CenteredChoicePopup(
                    title: "sign_identity_import".localized,
                    subtitle: "sign_identity_import_hint".localized,
                    onDismiss: { showIdentityImportMenu = false }
                ) {
                    CenteredChoiceRow(
                        icon: "key.horizontal.fill",
                        title: "sign_import_cert".localized,
                        subtitle: "sign_identity_import_cert_hint".localized,
                        tint: accent
                    ) {
                        showIdentityImportMenu = false
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            showCertificateImporter = true
                        }
                    }
                    CenteredChoiceRow(
                        icon: "doc.badge.gearshape",
                        title: "sign_import_profile".localized,
                        subtitle: "sign_identity_import_profile_hint".localized,
                        tint: .cyan
                    ) {
                        showIdentityImportMenu = false
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            showProfileImporter = true
                        }
                    }
                }
                .zIndex(20)
            }
    }

    private var identityCardView: some SwiftUI.View {
        SigningIdentityCard(
            certificate: certificate,
            profile: profile,
            certificates: store.certificates,
            profiles: store.profiles,
            accent: accent,
            colorScheme: colorScheme,
            isCheckingRevocation: ocspChecking,
            onAdd: {
                SoundEffects.play(.pop)
                showAdvancedSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showIdentityImportMenu = true
                }
            },
            onShowDetail: {
                SoundEffects.play(.tap)
                showCertificateDetail = true
            },
            onShowEntitlements: {
                SoundEffects.play(.tap)
                showEntitlements = true
            },
            onCheckRevocation: { checkRevocation() },
            onSelectCertificate: { item in
                SoundEffects.play(.tick)
                store.selectCertificate(item.id)
                autoSelectProfileForCurrentIPA(preferredCertificate: item)
            },
            onSelectProfile: { id in
                SoundEffects.play(.tick)
                store.selectProfile(id)
            },
            onImportCertificate: {
                SoundEffects.play(.pop)
                showAdvancedSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showCertificateImporter = true
                }
            },
            onImportProfile: {
                SoundEffects.play(.pop)
                showAdvancedSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showProfileImporter = true
                }
            },
            onDeleteCertificate: {
                SoundEffects.play(.swipe)
                if let certificate { store.deleteCertificate(certificate) }
            },
            onDeleteProfile: {
                SoundEffects.play(.swipe)
                if let profile { store.deleteProfile(profile) }
            },
            onManage: {
                SoundEffects.play(.pop)
                showAdvancedSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showCredentialsCenter = true
                }
            },
            initiallyCollapsed: true
        )
    }

    private func checkRevocation() {
        guard let certificate, let profile, let password = certificatePassword else {
            AppPresenter.shared.present(alert: AppAlert(
                title: "sign_ocsp_missing".localized,
                message: "sign_ocsp_missing_message".localized
            ))
            return
        }
        let certificateURL = store.certificateURL(for: certificate)
        let profileURL = store.profileURL(for: profile)
        SoundEffects.play(.scan)
        ocspChecking = true
        tasks.replace(key: "ocsp") { token in
            let result: (Int32, Date?, String?) = await withCheckedContinuation { continuation in
                Zsign.checkRevokage(
                    provisionPath: profileURL.path,
                    p12Path: certificateURL.path,
                    p12Password: password
                ) { status, date, error in
                    continuation.resume(returning: (status, date, error))
                }
            }
            guard self.tasks.isCurrent(token, for: "ocsp") else { return }
            self.ocspChecking = false
            let dateTextValue = result.1.map { self.dateText($0) } ?? "—"
            switch result.0 {
            case 0:
                AppPresenter.shared.present(alert: AppAlert(
                    title: "sign_ocsp_good_title".localized,
                    message: String(format: "sign_ocsp_good_message".localized, dateTextValue)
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

    private var originalAppBundleID: String {
        selectedIPA?.bundleIdentifier ?? ""
    }

    private var targetAppBundleID: String {
        let trimmed = trimmedBundleID
        let raw = trimmed.isEmpty ? originalAppBundleID : trimmed
        let normalized = normalizedCertificateID(raw)
        return normalized.isEmpty ? raw : normalized
    }

    private var extensionIDOverrideActive: Bool {
        !originalAppBundleID.isEmpty
            && targetAppBundleID != originalAppBundleID
    }

    private func derivedExtensionID(for target: SigningTarget) -> String {
        guard target.kind != .main else { return targetAppBundleID }
        let original = target.bundleIdentifier
        guard !original.isEmpty else { return targetAppBundleID }
        guard extensionIDOverrideActive else { return original }
        if original == targetAppBundleID || original.hasPrefix(targetAppBundleID + ".") {
            return original
        }
        if original == originalAppBundleID {
            return targetAppBundleID
        }
        if original.hasPrefix(originalAppBundleID + ".") {
            return targetAppBundleID + String(original.dropFirst(originalAppBundleID.count))
        }
        let suffix = original.split(separator: ".").suffix(2).joined(separator: ".")
        return suffix.isEmpty ? targetAppBundleID : targetAppBundleID + "." + suffix
    }

    private func separateProfile(for target: SigningTarget, bundleID: String) -> SigningProfile? {
        guard useTargetProfiles, target.kind != .main, let profile else { return nil }
        let team = profile.teamID
        let candidates = store.profiles.filter { candidate in
            guard candidate.id != profile.id else { return false }
            guard team.isEmpty || candidate.teamID == team else { return false }
            guard candidate.covers(bundleID: bundleID) else { return false }
            return isTargetProfileUsable(candidate)
        }
        return candidates.sorted { lhs, rhs in
            let lhsExact = lhs.bundleIDPattern == bundleID
            let rhsExact = rhs.bundleIDPattern == bundleID
            if lhsExact != rhsExact { return lhsExact }
            return lhs.bundleIDPattern.count > rhs.bundleIDPattern.count
        }.first
    }

    private func choice(for target: SigningTarget) -> ExtensionCredentialChoice {
        extensionChoices[target.bundlePath] ?? ExtensionCredentialChoice()
    }

    private func certificateForChoice(_ choice: ExtensionCredentialChoice) -> SigningCertificate? {
        if let id = choice.certificateID {
            return store.certificates.first { $0.id == id }
        }
        return certificate
    }

    private func profileMatchesCertificate(_ candidate: SigningProfile, certificate candidateCertificate: SigningCertificate?) -> Bool {
        guard let candidateCertificate else { return true }
        if let expiry = candidate.expiresAt, expiry < Date() { return false }
        if !candidateCertificate.teamID.isEmpty,
           !candidate.teamID.isEmpty,
           candidateCertificate.teamID != candidate.teamID {
            return false
        }
        if let fingerprint = candidateCertificate.fingerprint,
           !fingerprint.isEmpty,
           let certificates = candidate.certificates,
           !certificates.isEmpty,
           !certificates.contains(where: { $0.fingerprint?.caseInsensitiveCompare(fingerprint) == .orderedSame }) {
            return false
        }
        let udid = deviceUDID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !udid.isEmpty,
           candidate.provisionsAllDevices != true,
           !candidate.isEnterprise {
            let devices = candidate.provisionedDevices ?? []
            if !devices.isEmpty, !devices.contains(where: { $0.caseInsensitiveCompare(udid) == .orderedSame }) {
                return false
            }
        }
        return true
    }

    private func bestProfile(for target: SigningTarget, certificate candidateCertificate: SigningCertificate?) -> SigningProfile? {
        let derived = derivedExtensionID(for: target)
        let original = target.bundleIdentifier
        let candidates = store.profiles.filter { candidate in
            guard profileMatchesCertificate(candidate, certificate: candidateCertificate) else { return false }
            return candidate.covers(bundleID: derived) || candidate.covers(bundleID: original)
        }
        return candidates.sorted { lhs, rhs in
            let lhsID = lhs.covers(bundleID: original) ? original : derived
            let rhsID = rhs.covers(bundleID: original) ? original : derived
            let lhsExact = lhs.bundleIDPattern == lhsID
            let rhsExact = rhs.bundleIDPattern == rhsID
            if lhsExact != rhsExact { return lhsExact }
            return lhs.bundleIDPattern.count > rhs.bundleIDPattern.count
        }.first
    }

    private func chosenProfile(for target: SigningTarget) -> SigningProfile? {
        guard target.kind != .main else { return nil }
        let current = choice(for: target)
        guard current.certificateID != nil || current.profileID != nil else { return nil }
        let selectedCertificate = certificateForChoice(current)
        if let profileID = current.profileID {
            return store.profiles.first { $0.id == profileID }
        }
        return bestProfile(for: target, certificate: selectedCertificate)
    }

    private func extensionID(for target: SigningTarget, profile candidate: SigningProfile) -> String {
        guard extensionIDOverrideActive else { return target.bundleIdentifier }
        let original = target.bundleIdentifier
        let derived = derivedExtensionID(for: target)
        if let mainProfile = profile, candidate.id == mainProfile.id {
            return derived
        }
        if candidate.covers(bundleID: derived) { return derived }
        if candidate.covers(bundleID: original) { return original }
        return derived
    }

    private func effectiveExtensionID(for target: SigningTarget) -> String {
        guard target.kind != .main else { return targetAppBundleID }
        let original = target.bundleIdentifier
        guard extensionIDOverrideActive else { return original }
        if let chosen = chosenProfile(for: target) {
            return extensionID(for: target, profile: chosen)
        }
        let derived = derivedExtensionID(for: target)
        guard useTargetProfiles else { return derived }
        if separateProfile(for: target, bundleID: derived) != nil {
            return derived
        }
        if separateProfile(for: target, bundleID: original) != nil {
            return original
        }
        return derived
    }

    private func matchedProfileForTarget(_ target: SigningTarget) -> SigningProfile? {
        guard let profile else { return nil }
        if target.kind == .main { return profile }
        if let chosen = chosenProfile(for: target) { return chosen }
        return separateProfile(for: target, bundleID: effectiveExtensionID(for: target))
    }

    private func isTargetProfileUsable(_ candidate: SigningProfile) -> Bool {
        guard let profile, candidate.id != profile.id else { return false }
        if let expiry = candidate.expiresAt, expiry < Date() { return false }
        if let certTeam = certificate?.teamID,
           !certTeam.isEmpty,
           !candidate.teamID.isEmpty,
           certTeam != candidate.teamID {
            return false
        }
        let udid = deviceUDID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !udid.isEmpty,
           candidate.provisionsAllDevices != true,
           !candidate.isEnterprise {
            let devices = candidate.provisionedDevices ?? []
            if !devices.isEmpty, !devices.contains(where: { $0.caseInsensitiveCompare(udid) == .orderedSame }) {
                return false
            }
        }
        if let fingerprint = certificate?.fingerprint,
           !fingerprint.isEmpty,
           let certificates = candidate.certificates,
           !certificates.isEmpty,
           !certificates.contains(where: { $0.fingerprint?.caseInsensitiveCompare(fingerprint) == .orderedSame }) {
            return false
        }
        return true
    }

    private func independentProfile(for target: SigningTarget) -> SigningProfile? {
        guard target.kind != .main else { return nil }
        return matchedProfileForTarget(target)
    }

    private var targetSigningCredentials: [SigningTargetCredentials] {
        guard let mainProfile = profile else { return [] }
        let removedPaths = Set(targetsToRemove.map(\.bundlePath))
        return targets.compactMap { target in
            guard target.kind != .main else { return nil }
            if removeWatchApp && target.kind == .watchApp { return nil }
            if removedPaths.contains(target.bundlePath) { return nil }
            let matched = mainProfile.isWildcard
                ? (independentProfile(for: target) ?? mainProfile)
                : mainProfile
            let selectedCertificate = mainProfile.isWildcard
                ? (certificateForChoice(choice(for: target)) ?? certificate)
                : certificate
            guard let selectedCertificate,
                  let password = store.password(for: selectedCertificate) else { return nil }
            let entitlements: Data?
            if matched.id == mainProfile.id {
                entitlements = extensionEntitlements(for: target, profile: mainProfile)
            } else {
                guard profileMatchesCertificate(matched, certificate: selectedCertificate) else { return nil }
                entitlements = matched.entitlementsData
            }
            return SigningTargetCredentials(
                targetID: target.id,
                bundlePath: target.bundlePath,
                originalBundleIdentifier: target.bundleIdentifier,
                bundleIdentifier: effectiveExtensionID(for: target),
                certificate: selectedCertificate,
                certificateURL: store.certificateURL(for: selectedCertificate),
                password: password,
                profile: matched,
                profileURL: store.profileURL(for: matched),
                entitlementsPlist: entitlements
            )
        }
    }

    private func extensionEntitlements(for target: SigningTarget, profile targetProfile: SigningProfile) -> Data? {
        if !targetProfile.isWildcard {
            return signingEntitlementsPlist ?? targetProfile.entitlementsData
        }
        var dictionary: [String: Any] = [:]
        if let data = signingEntitlementsPlist,
           let parsed = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            dictionary = parsed
        } else if let data = targetProfile.entitlementsData,
                  let parsed = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            dictionary = parsed
        } else {
            return targetProfile.entitlementsData
        }
        let team = targetProfile.teamID
        let bundleID = effectiveExtensionID(for: target)
        if !team.isEmpty, !bundleID.isEmpty {
            dictionary["application-identifier"] = "\(team).\(bundleID)"
            if dictionary["com.apple.application-identifier"] != nil {
                dictionary["com.apple.application-identifier"] = "\(team).\(bundleID)"
            }
        }
        return try? PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
    }

    private var hintText: String {
        if certificate == nil || profile == nil || selectedIPA == nil {
            return "sign_hint_select_all".localized
        }
        if certificatePassword == nil {
            return "sign_hint_password_missing".localized
        }
        if hasBlockingIssues {
            return "sign_hint_fix_issues".localized
        }
        return "sign_hint_ready".localized
    }

    private var signActionView: some SwiftUI.View {
        SigningActionCard(
            canSign: canSign,
            isRunning: session.isRunning,
            accent: accent,
            autoInstall: $autoInstallAfterSign,
            onTap: {
                if canSign {
                    startSigning()
                } else {
                    presentError(message: hintText)
                }
            },
            externalPhase: session.outcome == .running ? .pending : (session.outcome == .completed ? .success : .idle)
        )
    }

    private var historyCardView: some SwiftUI.View {
        SigningHistoryCard(
            records: historyStore.records,
            accent: accent,
            // 加速：点行即把该产物装载回签名表单，改配置即可重签
            onSelect: { record in
                guard historyStore.fileExists(for: record) else {
                    presentError(message: "sign_history_file_missing".localized)
                    return
                }
                SoundEffects.play(.pop)
                Haptics.soft()
                applyIPA(historyStore.outputURL(for: record))
                TopBannerPresenter.shared.show(TopBanner(
                    message: record.outputName,
                    systemImage: "arrow.counterclockwise"
                ))
            },
            onInstall: { record in
                guard historyStore.fileExists(for: record) else {
                    presentError(message: "sign_history_file_missing".localized)
                    return
                }
                SoundEffects.play(.pop)
                installIPA(historyStore.outputURL(for: record))
            },
            onShare: { record in
                guard historyStore.fileExists(for: record) else {
                    presentError(message: "sign_history_file_missing".localized)
                    return
                }
                SoundEffects.play(.pop)
                shareFile = ShareFile(url: historyStore.outputURL(for: record))
            },
            onDelete: { record in
                IslandGenie.swallow(id: "sign-history-\(record.id)", cornerRadius: 12)
                guard historyStore.delete(record) else {
                    presentError(message: "sign_delete_failed".localized)
                    return
                }
                SoundEffects.play(.swipe)
            },
            onToggleHidden: { record in
                historyStore.setHidden(record, hidden: record.isHidden != true)
            }
        )
    }

    private var extensionCardView: some SwiftUI.View {
        SigningExtensionCard(
            title: "sign_pane_plugins".localized,
            injections: injections,
            accent: accent,
            colorScheme: colorScheme,
            onAdd: { showInjectionMenu = true },
            onEditTargets: { injection in
                targetEditingInjectionID = injection.id
                showTargetSheet = true
            },
            onRemove: { id in injections.removeAll { $0.id == id } },
            onToggleWeak: { id, weak in
                if let index = injections.firstIndex(where: { $0.id == id }) {
                    injections[index].weak = weak
                }
            },
        )
    }

    private var configCardView: some SwiftUI.View {
        SigningConfigCard(
            bundleID: $bundleID,
            displayName: $displayName,
            version: $version,
            customization: $customization,
            removeProvision: $removeProvision,
            removeWatchApp: $removeWatchApp,
            removeUncoveredExtensions: $removeUncoveredExtensions,
            useTargetProfiles: $useTargetProfiles,
            isolateKeychain: $isolateKeychain,
            dropUnsignableEntitlements: $dropUnsignableEntitlements,
            removeICloudEntitlements: $removeICloudEntitlements,
            keepGetTaskAllow: $keepGetTaskAllow,
            increasedMemoryLimit: $increasedMemoryLimit,
            originalBundleID: selectedIPA?.bundleIdentifier ?? "",
            originalDisplayName: selectedIPA?.displayName ?? "",
            originalVersion: selectedIPA?.version ?? "",
            targets: targets,
            hasProfile: profile != nil,
            extensionIDOverrideActive: extensionIDOverrideActive,
            hasExtensionTargets: !availableTargets.filter { $0.kind != .main }.isEmpty,
            extensionChoicesCount: extensionChoices.count,
            entitlementsMode: entitlementsMode,
            validationIssues: validationIssues,
            deviceUDID: deviceUDID,
            accent: accent,
            colorScheme: colorScheme,
            effectiveExtensionID: { effectiveExtensionID(for: $0) },
            onShowExtensionCredentials: {
                showAdvancedSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showExtensionCredentials = true
                }
            },
            onShowDeviceSheet: { showDeviceSheet = true },
            onShowEntitlements: { showEntitlements = true },
            onFillCertificateID: { fillCertificateIDFromProfile() },
            onPickIconFromFiles: {
                showAdvancedSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showIconImporter = true
                }
            }
        )
    }

    private func autoSelectProfileForCurrentIPA(preferredCertificate: SigningCertificate? = nil) {
        guard let ipa = selectedIPA else { return }
        let targetCertificate = preferredCertificate ?? certificate
        guard let best = store.bestProfile(for: ipa.bundleIdentifier, certificate: targetCertificate) else { return }
        if profile?.id != best.id {
            _ = store.selectBestProfile(for: ipa.bundleIdentifier, certificate: targetCertificate)
        }
    }

    private func dateText(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    private func startSigning() {
        guard canSign,
              let certificate,
              let profile,
              let ipa = selectedIPA,
              let password = certificatePassword else {
            presentError(message: hintText)
            return
        }
        let finalBundleID = trimmedBundleID.isEmpty ? ipa.bundleIdentifier : trimmedBundleID
        let finalName = trimmedDisplayName.isEmpty ? ipa.displayName : trimmedDisplayName
        let finalVersion = trimmedVersion.isEmpty ? (ipa.build.isEmpty ? ipa.version : ipa.build) : trimmedVersion
        let isSigningSelf = finalBundleID == Bundle.main.bundleIdentifier
        let effectiveInjections = injections.map { item in
            var copy = item
            if removeWatchApp {
                copy.targets = copy.targets.filter { !$0.hasPrefix("Watch/") }
                if copy.targets.isEmpty {
                    copy.targets = ["."]
                }
            }
            return copy
        }.filter { item in
            !(isSigningSelf && item.name == "内购破解.dylib")
        }

        let taskRequest = SigningIPTask(
            ipa: ipa,
            certificate: certificate,
            certificateURL: store.certificateURL(for: certificate),
            profile: profile,
            profileURL: store.profileURL(for: profile),
            password: password,
            bundleIdentifier: finalBundleID,
            displayName: finalName,
            version: finalVersion,
            removeProvision: removeProvision,
            entitlementsPlist: signingEntitlementsPlist,
            injections: effectiveInjections,
            removeWatchApp: removeWatchApp,
            removeTargetPaths: targetsToRemove.map(\.bundlePath),
            targetCredentials: targetSigningCredentials,
            customization: customization,
            outputDirectory: store.signedOutputDirectory
        )
        pendingSigningMetadata = PendingSigningMetadata(
            inputName: ipa.fileName,
            inputURL: ipa.url,
            bundleID: finalBundleID,
            version: finalVersion,
            displayName: finalName,
            certificateName: certificate.commonName,
            profileName: profile.displayName,
            profileExpiresAt: profile.expiresAt,
            injectionNames: effectiveInjections.map(\.name),
            certificateID: certificate.id,
            profileID: profile.id
        )
        didAutoInstall = false
        session.start(taskRequest)
    }

    private func shareOutput() {
        guard let output = session.outputURL else { return }
        shareFile = ShareFile(url: output)
    }

    private struct PendingSigningMetadata {
        let inputName: String
        let inputURL: URL
        let bundleID: String
        let version: String
        let displayName: String
        let certificateName: String
        let profileName: String
        let profileExpiresAt: Date?
        let injectionNames: [String]
        let certificateID: UUID
        let profileID: UUID
    }

    private func recordSigningResult() {
        guard let metadata = pendingSigningMetadata,
              let output = session.outputURL else { return }
        let record = historyStore.append(
            inputName: metadata.inputName,
            outputName: output.lastPathComponent,
            bundleId: metadata.bundleID,
            version: metadata.version,
            displayName: metadata.displayName,
            certificateName: metadata.certificateName,
            profileName: metadata.profileName,
            profileExpiresAt: metadata.profileExpiresAt,
            injectionNames: metadata.injectionNames,
            certificateID: metadata.certificateID,
            profileID: metadata.profileID
        )
        historyStore.retainSource(from: metadata.inputURL, for: record.id)
        pendingSigningMetadata = nil
    }

    private func refreshFromHistory(_ record: SigningHistoryRecord) {
        guard let source = historyStore.retainedSourceURL(for: record) else {
            presentError(message: "sign_history_refresh_source_missing".localized)
            return
        }
        guard let certificateID = record.certificateID,
              store.certificates.contains(where: { $0.id == certificateID }),
              let profileID = record.profileID,
              store.profiles.contains(where: { $0.id == profileID }) else {
            presentError(message: "sign_history_refresh_identity_missing".localized)
            return
        }
        store.selectCertificate(certificateID)
        store.selectProfile(profileID)
        pendingRefreshRecord = record
        applyIPA(source)
    }

    private func attemptAutoInstall() {
        guard autoInstallAfterSign, !didAutoInstall, !isInstalling else { return }
        guard session.outcome == .completed, let output = session.outputURL else { return }
        didAutoInstall = true
        installIPA(output)
    }

    private func installOutput() {
        guard let output = session.outputURL else { return }
        installIPA(output)
    }

    private func installIPA(_ output: URL) {
        guard !isInstalling else { return }
        guard let info = try? SigningIPAInfo.read(url: output) else {
            presentError(message: "sign_err_invalid_ipa".localized)
            return
        }
        if info.bundleIdentifier == Bundle.main.bundleIdentifier {
            if EnvironmentDetector.shared.isTrollStore {
                beginTrollStoreInstall(output)
                return
            }
            AppPresenter.shared.present(alert: AppAlert(
                title: "sign_install_self_title".localized,
                message: "sign_install_self_confirm".localized,
                primaryTitle: "sign_install_continue".localized,
                onPrimary: { self.beginInstall(output) },
                secondaryTitle: "cancel".localized
            ))
            return
        }
        beginInstall(output)
    }

    private func beginTrollStoreInstall(_ output: URL) {
        isInstalling = true
        tasks.replace(key: "install") { token in
            do {
                try await SigningInstaller.installViaTrollStore(ipaURL: output)
                guard self.tasks.isCurrent(token, for: "install") else { return }
                self.isInstalling = false
                TopBannerPresenter.shared.show(TopBanner(
                    message: "sign_install_self_trollstore".localized,
                    systemImage: "checkmark.seal.fill"
                ))
            } catch {
                guard self.tasks.isCurrent(token, for: "install") else { return }
                print("[SignInstall] TrollStore install failed: \(error.localizedDescription)")
                self.isInstalling = false
                let localizedFailure = "sign_install_failed_message".localized
                AppPresenter.shared.present(alert: AppAlert(
                    title: "sign_error_title".localized,
                    message: localizedFailure
                ))
            }
        }
    }

    private func beginInstall(_ output: URL) {
        isInstalling = true
        tasks.replace(key: "install") { token in
            do {
                try await SigningInstaller.install(ipaURL: output)
                guard self.tasks.isCurrent(token, for: "install") else { return }
                self.isInstalling = false
                TopBannerPresenter.shared.show(TopBanner(
                    message: "sign_install_handed_off".localized,
                    systemImage: "checkmark.seal.fill"
                ))
            } catch {
                guard self.tasks.isCurrent(token, for: "install") else { return }
                print("[SignInstall] \(error.localizedDescription)")
                self.isInstalling = false
                let localizedFailure = "sign_install_failed_message".localized
                AppPresenter.shared.present(alert: AppAlert(
                    title: "sign_error_title".localized,
                    message: localizedFailure
                ))
            }
        }
    }

    private func applyIPA(_ url: URL) {
        isLoadingIPA = true
        Task {
            do {
                let info = try await Task.detached { try SigningIPAInfo.read(url: url) }.value
                let scanned = (try? await Task.detached { try SigningTargetScanner.scan(ipaURL: url) }.value) ?? []
                await MainActor.run {
                    selectedIPA = info
                    bundleID = info.bundleIdentifier
                    if pendingRefreshRecord == nil {
                        autoSelectProfileForCurrentIPA()
                    }
                    displayName = info.displayName
                    version = info.version
                    targets = scanned.isEmpty ? [SigningTarget.mainFallback(info: info)] : scanned
                    normalizeInjectionTargets()
                    isLoadingIPA = false
                    if let record = pendingRefreshRecord {
                        bundleID = record.bundleId
                        displayName = record.displayName
                        version = record.version
                        pendingRefreshRecord = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            startSigning()
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    isLoadingIPA = false
                    presentError(error)
                }
            }
        }
    }

    private func handleCertificateImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                pendingCertificateData = data
                pendingCertificateName = url.lastPathComponent
                showCertificateSheet = true
            } catch {
                presentError(error)
            }
        case .failure(let error):
            presentError(error)
        }
    }

    private func handleProfileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                _ = try store.importProfile(data: data, originalFileName: url.lastPathComponent)
            } catch {
                presentError(error)
            }
        case .failure(let error):
            presentError(error)
        }
    }

    private func handlePickedIPA(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ext == "ipa" || ext == "zip" else {
            presentError(message: "sign_import_wrong_type".localized)
            return
        }
        isLoadingIPA = true
        Task {
            do {
                let destination = try await store.importIPABackground(from: url)
                await MainActor.run {
                    applyIPA(destination)
                }
            } catch {
                await MainActor.run {
                    isLoadingIPA = false
                    presentError(error)
                }
            }
        }
    }

    private func fillCertificateIDFromProfile() {
        guard let profile else { return }
        let raw = profile.applicationIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("*") else {
            presentError(message: "sign_certificate_id_wildcard".localized)
            return
        }
        let normalized = normalizedCertificateID(raw)
        bundleID = normalized.isEmpty ? raw : normalized
    }

    private func normalizedCertificateID(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }
        if let dot = value.firstIndex(of: ".") {
            let prefix = String(value[..<dot])
            if prefix.count == 10,
               prefix.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) {
                value = String(value[value.index(after: dot)...])
            }
        }
        return value
    }

    private func handleIdentityImport(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let certificateFiles = urls.filter { $0.pathExtension.lowercased() == "p12" }
        let profileFiles = urls.filter { $0.pathExtension.lowercased() == "mobileprovision" }
        for url in profileFiles {
            guard let data = try? Data(contentsOf: url) else { continue }
            _ = try? store.importProfile(data: data, originalFileName: url.lastPathComponent)
        }
        pendingCertificateQueue = certificateFiles
        advanceCertificateQueue()
    }

    private func advanceCertificateQueue() {
        guard pendingCertificateData == nil, !pendingCertificateQueue.isEmpty else { return }
        let url = pendingCertificateQueue.removeFirst()
        guard let data = try? Data(contentsOf: url) else {
            advanceCertificateQueue()
            return
        }
        pendingCertificateName = url.lastPathComponent
        pendingCertificateData = data
        showCertificateSheet = true
    }

    private func consumeSigningHandoff() {
        guard let url = handoff.pendingIPA else { return }
        handoff.pendingIPA = nil
        applyIPA(url)
        // 加速链路反馈：交接到达有明确确认（文件名横幅 + 触觉）
        Haptics.soft()
        TopBannerPresenter.shared.show(TopBanner(
            message: url.lastPathComponent,
            systemImage: "signature"
        ))
    }

    private var availableTargets: [SigningTarget] {
        let base: [SigningTarget]
        if targets.isEmpty {
            base = [
                SigningTarget(
                    id: ".",
                    bundlePath: ".",
                    displayName: "sign_target_main".localized,
                    bundleIdentifier: "",
                    executableName: "",
                    kind: .main,
                    extensionPoint: nil,
                    requiredEntitlementKeys: [],
                    requiredAppGroups: [],
                    requiredKeychainGroups: [],
                    hasOriginalProfile: false
                )
            ]
        } else {
            base = targets
        }
        var available = base
        if removeWatchApp {
            available = available.filter { $0.kind != .watchApp }
        }
        return available
    }

    private var targetsToRemove: [SigningTarget] {
        guard removeUncoveredExtensions else { return [] }
        return uncoveredExtensionTargets
    }

    private var uncoveredExtensionTargets: [SigningTarget] {
        guard let profile else { return [] }
        return targets.filter { target in
            guard target.kind != .main,
                  !(removeWatchApp && target.kind == .watchApp),
                  !target.bundleIdentifier.isEmpty else { return false }
            if independentProfile(for: target) != nil { return false }
            return profile.bundleIDPattern != "*" &&
                profile.bundleIDPattern != target.bundleIdentifier
        }
    }

    private var targetBinding: Binding<Set<String>> {
        Binding(
            get: {
                guard let id = targetEditingInjectionID,
                      let item = injections.first(where: { $0.id == id }) else { return ["."] }
                return item.targets
            },
            set: { newValue in
                guard let id = targetEditingInjectionID,
                      let index = injections.firstIndex(where: { $0.id == id }) else { return }
                var value = newValue
                if value.isEmpty { value = ["."] }
                injections[index].targets = value
            }
        )
    }

    private func targetSummary(_ injection: SigningInjection) -> String {
        let extensionCount = injection.targets.filter { $0 != "." }.count
        let mainSelected = injection.targets.contains(".")
        if extensionCount == 0 {
            return mainSelected ? "sign_target_main".localized : "sign_target_none".localized
        }
        if mainSelected {
            return String(format: "sign_target_summary".localized, extensionCount)
        }
        return String(format: "sign_target_summary_extensions".localized, extensionCount)
    }

    private func normalizeInjectionTargets() {
        let valid = Set(availableTargets.map(\.id))
        for index in injections.indices {
            var item = injections[index]
            item.targets = item.targets.intersection(valid)
            if item.targets.isEmpty {
                item.targets = ["."]
            }
            injections[index] = item
        }
    }

    private func seedDefaultInjectionIfNeeded() {
        guard !didSeedDefaultInjection else { return }
        guard injections.isEmpty else {
            didSeedDefaultInjection = true
            return
        }
        guard let url = builtInInjectionURL() else { return }
        didSeedDefaultInjection = true
        injections.append(
            SigningInjection(
                url: url,
                name: "内购破解.dylib",
                isFramework: false,
                targets: ["."],
                weak: true
            )
        )
    }

    private func builtInInjectionURL() -> URL? {
        let bundleURL = Bundle.main.bundleURL
        let candidates = [
            bundleURL.appendingPathComponent("InAppPurchase.dylib"),
            bundleURL.appendingPathComponent("内购破解.dylib")
        ]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        if let url = Bundle.main.url(forResource: "InAppPurchase", withExtension: "dylib") {
            return url
        }
        return Bundle.main.url(forResource: "内购破解", withExtension: "dylib")
    }

    private func handleIconImport(_ urls: [URL]) {
        guard let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), UIImage(data: data) != nil else {
            presentError(message: "sign_customize_icon_failed".localized)
            return
        }
        customization.iconData = data
    }

    private func handleDylibImport(_ result: Result<[URL], Error>) {       switch result {
        case .success(let urls):
            for url in urls {
                do {
                    let destination = try store.importInjection(from: url, isFramework: false)
                    injections.append(SigningInjection(url: destination, name: url.lastPathComponent, isFramework: false))
                } catch {
                    presentError(error)
                }
            }
        case .failure(let error):
            presentError(error)
        }
    }

    private func handleFrameworkImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                guard url.pathExtension.lowercased() == "framework" else {
                    presentError(message: "sign_injection_framework_invalid".localized)
                    continue
                }
                do {
                    let destination = try store.importInjection(from: url, isFramework: true)
                    injections.append(SigningInjection(url: destination, name: url.lastPathComponent, isFramework: true))
                } catch {
                    presentError(error)
                }
            }
        case .failure(let error):
            presentError(error)
        }
    }

    private func presentError(_ error: Error) {
        presentError(message: error.localizedDescription)
    }

    private func presentError(message: String) {
        AppPresenter.shared.present(alert: AppAlert(
            title: "sign_error_title".localized,
            message: message
        ))
    }

    private var p12Type: UTType {
        UTType(filenameExtension: "p12") ?? .data
    }

    private var profileType: UTType {
        UTType(filenameExtension: "mobileprovision") ?? .data
    }

    private var ipaTypes: [UTType] {
        var types: [UTType] = [.data, .archive]
        if let ipa = UTType(filenameExtension: "ipa") {
            types.append(ipa)
        }
        if let apple = UTType("com.apple.itunes.ipa") {
            types.append(apple)
        }
        var seen = Set<String>()
        return types.filter { seen.insert($0.identifier).inserted }
    }

    private var dylibType: UTType {
        UTType(filenameExtension: "dylib") ?? .data
    }
}
