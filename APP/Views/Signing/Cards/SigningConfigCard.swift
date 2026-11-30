import SwiftUI
import PhotosUI
import ImageIO

enum SigningConfigGroup: String, CaseIterable, Identifiable {
    case credentials
    case entitlements
    case customize
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .credentials: return "sign_config_group_signing".localized
        case .entitlements: return "sign_config_group_entitlements".localized
        case .customize: return "sign_customize_section".localized
        case .advanced: return "sign_config_group_advanced".localized
        }
    }

    var icon: String {
        switch self {
        case .credentials: return "checkmark.seal"
        case .entitlements: return "checkmark.shield"
        case .customize: return "wand.and.stars"
        case .advanced: return "scissors"
        }
    }
}

struct SigningConfigCard: SwiftUI.View {
    @EnvironmentObject private var themeManager: ThemeManager

    @Binding var bundleID: String
    @Binding var displayName: String
    @Binding var version: String
    @Binding var customization: SigningCustomization
    @Binding var removeProvision: Bool
    @Binding var removeWatchApp: Bool
    @Binding var removeUncoveredExtensions: Bool
    @Binding var useTargetProfiles: Bool
    @Binding var isolateKeychain: Bool
    @Binding var dropUnsignableEntitlements: Bool
    @Binding var removeICloudEntitlements: Bool
    @Binding var keepGetTaskAllow: Bool
    @Binding var increasedMemoryLimit: Bool

    let originalBundleID: String
    let originalDisplayName: String
    let originalVersion: String

    let targets: [SigningTarget]
    let hasProfile: Bool
    let extensionIDOverrideActive: Bool
    let hasExtensionTargets: Bool
    let autoMatchedTargetCount: Int
    let extensionChoicesCount: Int
    let entitlementsMode: SigningEntitlementsMode
    let validationIssues: [SigningIssue]
    let deviceUDID: String
    let accent: Color
    let colorScheme: ColorScheme
    let effectiveExtensionID: (SigningTarget) -> String

    let onShowExtensionCredentials: () -> Void
    let onShowDeviceSheet: () -> Void
    let onShowEntitlements: () -> Void
    let onFillCertificateID: () -> Void
    let onPickIconFromFiles: () -> Void

    @State private var collapsedGroups: Set<SigningConfigGroup> = [.advanced]
    @State private var photoItem: PhotosPickerItem?
    @State private var iconPreview: UIImage?

    var body: some SwiftUI.View {
        SigningSectionCard(
            title: "sign_config_section".localized,
            icon: "slider.horizontal.3",
            accent: accent
        ) {
            VStack(alignment: .leading, spacing: 12) {
                group(.credentials, count: credentialsCount) { credentialsContent }
                groupDivider
                group(.entitlements, count: entitlementsCount) { entitlementsContent }
                groupDivider
                group(.customize, count: customizeCount) { customizeContent }
                groupDivider
                group(.advanced, count: advancedCount) { advancedContent }

                if !validationIssues.isEmpty {
                    issuesBlock
                }
            }
        }
        .onAppear {
            iconPreview = Self.previewImage(from: customization.iconData)
        }
        .onChange(of: customization.iconData) { _, newValue in
            iconPreview = Self.previewImage(from: newValue)
        }
        .onChange(of: photoItem) { _, newValue in
            guard let newValue else { return }
            Task {
                let data = try? await newValue.loadTransferable(type: Data.self)
                await MainActor.run {
                    photoItem = nil
                    guard let data, Self.previewImage(from: data) != nil else {
                        AppPresenter.shared.present(alert: AppAlert(
                            title: "sign_error_title".localized,
                            message: "sign_customize_icon_failed".localized
                        ))
                        return
                    }
                    customization.iconData = data
                }
            }
        }
    }

    private var credentialsCount: Int {
        var count = 0
        if !bundleID.isEmpty, bundleID != originalBundleID { count += 1 }
        if extensionChoicesCount > 0 { count += 1 }
        if !deviceUDID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { count += 1 }
        return count
    }

    private var entitlementsCount: Int {
        var count = entitlementsMode == .profile ? 0 : 1
        if isolateKeychain { count += 1 }
        if dropUnsignableEntitlements { count += 1 }
        if removeICloudEntitlements { count += 1 }
        if keepGetTaskAllow { count += 1 }
        if increasedMemoryLimit { count += 1 }
        return count
    }

    private var customizeCount: Int {
        var count = customization.enabledOptionCount
        if customization.removeURLSchemes { count -= 1 }
        if !displayName.isEmpty, displayName != originalDisplayName { count += 1 }
        if !version.isEmpty, version != originalVersion { count += 1 }
        return max(0, count)
    }

    private var advancedCount: Int {
        var count = 0
        if removeProvision { count += 1 }
        if removeWatchApp { count += 1 }
        if removeUncoveredExtensions { count += 1 }
        if customization.removeURLSchemes { count += 1 }
        return count
    }

    private var groupDivider: some SwiftUI.View {
        Rectangle()
            .fill(themeManager.hairline(0.08))
            .frame(height: 0.5)
    }

    private func group<Content: SwiftUI.View>(
        _ item: SigningConfigGroup,
        count: Int,
        @ViewBuilder content: () -> Content
    ) -> some SwiftUI.View {
        VStack(alignment: .leading, spacing: 0) {
            groupHeader(item, count: count)
            if !collapsedGroups.contains(item) {
                content()
                    .padding(.top, 10)
            }
        }
    }

    private func groupHeader(_ item: SigningConfigGroup, count: Int) -> some SwiftUI.View {
        let expanded = !collapsedGroups.contains(item)
        return Button {
            SoundEffects.play(.bloom)
            withAnimation(.easeInOut(duration: 0.2)) {
                if expanded {
                    collapsedGroups.insert(item)
                } else {
                    collapsedGroups.remove(item)
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: item.icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accent.opacity(0.9))
                    .frame(width: 13)

                Text(item.title)
                    .font(.app(size: 11.5, weight: .bold))
                    .foregroundStyle(themeManager.textPrimary)

                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(accent.opacity(0.12)))
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var credentialsContent: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 10) {
            SigningLabeledField(
                title: "sign_bundle_id".localized,
                text: $bundleID,
                mono: true,
                colorScheme: colorScheme
            )

            HStack(spacing: 6) {
                Text("sign_certificate_id_hint".localized)
                    .font(.app(size: 9))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Button(action: onFillCertificateID) {
                    Text("sign_fill_from_profile".localized)
                        .font(.app(size: 10, weight: .medium))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
                .disabled(!hasProfile)
                .opacity(hasProfile ? 1 : 0.45)
            }

            if extensionIDOverrideActive {
                extensionIDOverride
            }

            extensionCredentialsRow

            optionToggle(
                "sign_use_target_profiles".localized,
                String(format: "sign_use_target_profiles_hint".localized, autoMatchedTargetCount),
                isOn: $useTargetProfiles
            )
            .disabled(!hasProfile || !hasExtensionTargets)
            .opacity(hasProfile && hasExtensionTargets ? 1 : 0.5)

            deviceRow
        }
    }

    private var entitlementsContent: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 10) {
            entitlementsModeRow

            Text("sign_ent_tuning".localized)
                .font(.app(size: 9, weight: .semibold))
                .foregroundStyle(themeManager.textTertiary)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 10) {
                optionToggle("sign_ent_isolate_keychain".localized, "sign_ent_isolate_keychain_hint".localized, isOn: $isolateKeychain, compact: true)
                optionToggle("sign_ent_drop_unsignable".localized, "sign_ent_drop_unsignable_hint".localized, isOn: $dropUnsignableEntitlements, compact: true)
                optionToggle("sign_ent_remove_icloud".localized, "sign_ent_remove_icloud_hint".localized, isOn: $removeICloudEntitlements, compact: true)
                optionToggle("sign_ent_keep_get_task_allow".localized, "sign_ent_keep_get_task_allow_hint".localized, isOn: $keepGetTaskAllow, compact: true)
                optionToggle("sign_ent_increased_memory".localized, "sign_ent_increased_memory_hint".localized, isOn: $increasedMemoryLimit, compact: true)
            }
        }
    }

    private var customizeContent: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 10) {
            iconRow

            SigningLabeledField(
                title: "sign_display_name".localized,
                text: $displayName,
                mono: false,
                colorScheme: colorScheme
            )
            SigningLabeledField(
                title: "sign_version".localized,
                text: $version,
                mono: true,
                colorScheme: colorScheme
            )

            appearanceRow
            minimumOSRow

            Rectangle()
                .fill(themeManager.subtleFill(0.06))
                .frame(height: 0.5)

            toggleRow("sign_customize_file_sharing".localized, isOn: $customization.fileSharing)
            toggleRow("sign_customize_document_browser".localized, isOn: $customization.documentBrowser)
            toggleRow("sign_customize_promotion".localized, isOn: $customization.proMotion)
            toggleRow("sign_customize_game_mode".localized, isOn: $customization.gameMode)
            toggleRow("sign_customize_ipad_fullscreen".localized, isOn: $customization.ipadFullScreen)
        }
    }

    private var advancedContent: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 10) {
            Text("sign_config_advanced_hint".localized)
                .font(.app(size: 9))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            optionToggle("sign_remove_provision".localized, "sign_remove_provision_hint".localized, isOn: $removeProvision)
            optionToggle("sign_remove_watch".localized, "sign_remove_watch_hint".localized, isOn: $removeWatchApp)
            optionToggle("sign_remove_uncovered_extensions".localized, "sign_remove_uncovered_extensions_hint".localized, isOn: $removeUncoveredExtensions)
                .disabled(!hasProfile)
                .opacity(hasProfile ? 1 : 0.5)
            toggleRow("sign_customize_remove_url".localized, isOn: $customization.removeURLSchemes)
        }
    }

    private var issuesBlock: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(validationIssues) { issue in
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: issue.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(issue.isError ? .red : .orange)
                        .padding(.top, 1)
                    Text(issue.text)
                        .font(.app(size: 10))
                        .foregroundStyle(issue.isError ? .red : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.red.opacity(0.05))
        )
    }

    private var extensionIDOverride: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 5) {
            Text("sign_extension_follow_hint".localized)
                .font(.app(size: 9))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("sign_extension_ids".localized)
                .font(.app(size: 9, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)

            ForEach(targets.filter { target in
                target.kind != .main
                    && !(removeWatchApp && target.kind == .watchApp)
            }.prefix(4)) { target in
                HStack(spacing: 6) {
                    Image(systemName: target.kind.icon)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(target.kind.title)
                        .font(.app(size: 10, weight: .medium))
                        .foregroundStyle(themeManager.textSecondary)
                    Spacer(minLength: 4)
                    Text(effectiveExtensionID(target))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(themeManager.subtleFill(colorScheme == .dark ? 0.05 : 0.03))
        )
    }

    private var extensionCredentialsRow: some SwiftUI.View {
        Button(action: onShowExtensionCredentials) {
            HStack(spacing: 10) {
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text("sign_extension_credentials".localized)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(themeManager.textPrimary)
                    Text("sign_extension_credentials_hint".localized)
                        .font(.app(size: 9))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                if extensionChoicesCount > 0 {
                    Text("\(extensionChoicesCount)")
                        .font(.app(size: 10, weight: .bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(accent.opacity(0.12)))
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(themeManager.subtleFill(colorScheme == .dark ? 0.05 : 0.03))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!hasExtensionTargets)
        .opacity(hasExtensionTargets ? 1 : 0.5)
    }

    private var deviceRow: some SwiftUI.View {
        Button(action: onShowDeviceSheet) {
            HStack(spacing: 9) {
                Image(systemName: "iphone")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("sign_device_title".localized)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(themeManager.textPrimary)
                    Text(deviceUDID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "sign_device_not_set".localized
                         : deviceUDID)
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var entitlementsModeRow: some SwiftUI.View {
        Button(action: onShowEntitlements) {
            HStack(spacing: 9) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("sign_ent_mode".localized)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(themeManager.textPrimary)
                    Text(entitlementsMode.title + " · " + entitlementsMode.hint)
                        .font(.app(size: 9))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var appearanceRow: some SwiftUI.View {
        HStack(spacing: 8) {
            Text("sign_customize_appearance".localized)
                .font(.app(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textPrimary)
            Spacer(minLength: 6)
            Picker("", selection: $customization.appearance) {
                ForEach(SigningAppAppearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 196)
        }
    }

    private var minimumOSRow: some SwiftUI.View {
        HStack(spacing: 8) {
            Text("sign_customize_min_os".localized)
                .font(.app(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textPrimary)
            Spacer(minLength: 6)
            Picker("", selection: $customization.minimumOS) {
                Text("sign_customize_min_os_keep".localized).tag("")
                ForEach(SigningCustomization.minimumOSOptions, id: \.self) { version in
                    Text("iOS \(version)").tag(version)
                }
            }
            .pickerStyle(.menu)
            .tint(accent)
        }
    }

    private var iconRow: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(accent.opacity(0.10))
                    if let iconPreview {
                        Image(uiImage: iconPreview)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "app.badge")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(accent.opacity(0.85))
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("sign_customize_icon".localized)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(themeManager.textPrimary)
                    Text("sign_customize_icon_hint".localized)
                        .font(.app(size: 9))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)
            }

            HStack(spacing: 6) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    chip(icon: "photo", title: "sign_customize_icon_photos".localized)
                }
                .buttonStyle(.plain)

                Button(action: onPickIconFromFiles) {
                    chip(icon: "folder", title: "sign_customize_icon_files".localized)
                }
                .buttonStyle(.plain)

                if customization.iconData != nil {
                    Button {
                        customization.iconData = nil
                        photoItem = nil
                    } label: {
                        chip(icon: "xmark", title: "sign_customize_icon_clear".localized)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some SwiftUI.View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.app(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textPrimary)
        }
        .tint(accent)
    }

    private func optionToggle(_ title: String, _ hint: String? = nil, isOn: Binding<Bool>, compact: Bool = false) -> some SwiftUI.View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(size: compact ? 11 : 12, weight: .medium))
                    .foregroundStyle(themeManager.textPrimary)
                if let hint {
                    Text(hint)
                        .font(.app(size: compact ? 8.5 : 9))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(accent)
    }

    private func chip(icon: String, title: String) -> some SwiftUI.View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(title)
                .font(.app(size: 10, weight: .semibold))
        }
        .foregroundStyle(accent)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(accent.opacity(0.10)))
    }

    private static func previewImage(from data: Data?) -> UIImage? {
        guard let data,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 132
              ] as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image)
    }
}
