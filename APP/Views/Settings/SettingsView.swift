import SwiftUI
import UIKit
import Foundation

private enum SettingsSection: Int, CaseIterable, Identifiable {
    case account
    case appearance
    case colorSlots
    case general
    case tabBar
    case sound
    case island
    case download
    case serial
    case icon
    case about

    var id: Int { rawValue }

    var showsTitle: Bool {
        switch self {
        case .colorSlots: return false
        default: return true
        }
    }

    var topSpacing: CGFloat { showsTitle ? 22 : 10 }
}

struct SettingsView: View {
    @State private var currentIcon = AppIconManager.shared.currentAlternateIconName
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var appStore: AppStore
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager
    @ObservedObject private var tabOrder = TabOrderStore.shared
    @ObservedObject private var languageManager = LanguageManager.shared

    @AppStorage("APP.userTintColor") private var selectedColorHex: String = "#007AFF"
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @State private var showingIconError = false
    @State private var iconErrorMessage = ""
    @State private var pendingIconID: String?
    @State private var showAccountSheet = false
    @State private var showUpdateSheet = false
    @State private var showSystemFontPicker = false
    @State private var cachedIcons: [AltIcon] = []
    @State private var scrollTracker = ScrollVelocityTracker()
    @Namespace private var themeSelectionNS

    private var allIcons: [AltIcon] {
        cachedIcons.isEmpty ? Self.builtinIcons : cachedIcons
    }

    private static let builtinIcons = AppIconView.getAllIconsFromFolder()

    @AppStorage(SoundEffects.enabledKey) private var soundEffects = true
    @AppStorage(SoundEffects.volumeKey) private var soundVolume = 1.0
    @AppStorage(SoundEffects.modeKey) private var soundModeRaw = SoundMode.standard.rawValue
    @ObservedObject private var islandSettings = IslandSettings.shared
    @AppStorage(DownloadConnectionSettings.key) private var downloadConnections = DownloadConnectionSettings.fallback
    @State private var showDeviceIdentitySheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidGlassBackdrop()
                    .environmentObject(themeManager)
                    .ignoresSafeArea()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(SettingsSection.allCases) { section in
                            sectionContent(section)
                                .padding(.top, section.topSpacing)
                        }

                        versionFooter
                            .padding(.top, 22)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                    .modifier(ScrollOffsetReporter(tracker: scrollTracker, space: "settingsScroll"))
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .modifier(ScrollOffsetObserver(tracker: scrollTracker))
                .coordinateSpace(name: "settingsScroll")
                    .glassScrollEdge()
                .safeAreaInset(edge: .top, spacing: 0) {
                    GlassNavigationHeader(title: "")
                        .glassTopBackground()
                }
                .modifier(HideTopScrollEdgeEffect())
                .background(Color.clear)
            }
            .animation(.easeInOut(duration: 0.32), value: themeManager.activePresetID)
            .animation(.easeInOut(duration: 0.28), value: themeManager.glassStyle)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarHidden(true)
            .onAppear {
                currentIcon = AppIconManager.shared.currentAlternateIconName
                if cachedIcons.isEmpty {
                    cachedIcons = AppIconView.getAllIconsFromFolder()
                }
            }
            .onChange(of: selectedColorHex) { _, newValue in
                if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                    for window in windowScene.windows {
                        window.tintColor = UIColor(Color(hex: newValue))
                    }
                }
            }
            .sheet(isPresented: $showDeviceIdentitySheet) {
                DeviceIdentityView()
                    .environmentObject(themeManager)
            }
            .sheet(isPresented: $showAccountSheet) {
                AccountSheetView()
                    .environmentObject(appStore)
                    .environmentObject(themeManager)
            }
            .sheet(isPresented: $showUpdateSheet) {
                UpdateSheet(checker: updateChecker)
                    .environmentObject(themeManager)
            }
            .sheet(isPresented: $showSystemFontPicker) {
                SystemFontPicker(
                    onPick: { family in
                        themeManager.customFontFamily = family
                        SoundEffects.play(.tick)
                        showSystemFontPicker = false
                    },
                    onCancel: { showSystemFontPicker = false }
                )
                .ignoresSafeArea()
            }
            .alert("icon_set_failed".localized, isPresented: $showingIconError) {
                Button("ok".localized, role: .cancel) { }
            } message: {
                Text(iconErrorMessage)
            }

        }
    }

    private var accountHeaderSection: some View {
        Button(action: {
            showAccountSheet = true
        }) {
            HStack(spacing: 14) {
                if let account = appStore.selectedAccount {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        themeManager.accentColor.opacity(0.26),
                                        themeManager.accentColor.opacity(0.04)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 70, height: 70)

                        AccountAvatarButton(size: 58)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(account.fullName.isEmpty ? account.email : account.fullName)
                            .font(.app(size: 19, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                            .lineLimit(1)

                        if !account.fullName.isEmpty {
                            Text(account.email)
                                .font(.app(size: 13))
                                .foregroundStyle(themeManager.textSecondary)
                                .lineLimit(1)
                        }

                        HStack(spacing: 5) {
                            Text(flag(country: account.countryCode))
                                .font(.system(size: 11))
                            Text(countryName(account.countryCode))
                                .font(.app(size: 11, weight: .medium))
                                .foregroundStyle(themeManager.textSecondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(themeManager.fillTertiary))
                    }
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        themeManager.accentColor.opacity(0.92),
                                        themeManager.accentColor.opacity(0.60)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 58, height: 58)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                            )
                            .shadow(color: themeManager.accentColor.hdrGlow.opacity(0.3), radius: 8, x: 0, y: 4)

                        Image(systemName: "person.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("sign_in_apple_id".localized)
                            .font(.app(size: 19, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)

                        Text("sign_in_apple_id_desc".localized)
                            .font(.app(size: 12))
                            .foregroundStyle(themeManager.textSecondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(themeManager.fillTertiary))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(alignment: .topTrailing) {
                RadialGradient(
                    stops: [
                        .init(color: themeManager.accentColor.opacity(0.22), location: 0),
                        .init(color: themeManager.accentColor.opacity(0.16), location: 0.42),
                        .init(color: themeManager.accentColor.opacity(0.06), location: 0.72),
                        .init(color: themeManager.accentColor.opacity(0), location: 1)
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: 75
                )
                .frame(width: 150, height: 150)
                .offset(x: 46, y: -78)
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous))
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: AppCorner.r(20), highlight: themeManager.subtleFill(0.05), scales: true))
        .liquidGlassSurface(cornerRadius: AppCorner.r(20), solid: true, showsRim: !themeManager.isDarkMode)
        .fluentCardOutline(cornerRadius: AppCorner.r(20), accent: themeManager.accentColor)
    }

    private func flag(country: String) -> String {
        let base: UInt32 = 127397
        var s = ""
        for v in country.uppercased().unicodeScalars {
            if let scalar = UnicodeScalar(base + v.value) {
                s.unicodeScalars.append(scalar)
            }
        }
        return s
    }

    private func countryName(_ code: String) -> String {
        let locale = LanguageManager.shared.locale
        return locale.localizedString(forRegionCode: code) ?? code.uppercased()
    }
}

extension SettingsView {
    private var availableTabStyles: [TabBarStyle] {
        if #available(iOS 18.0, *) {
            return TabBarStyle.allCases
        }
        return TabBarStyle.allCases.filter { $0 != .floatingCard }
    }

    @ViewBuilder
    private var tabBarRowContent: some View {
        VStack(spacing: 0) {
            ForEach(Array(availableTabStyles.enumerated()), id: \.element.id) { index, style in
                tabBarStyleItem(style: style)
                if index < availableTabStyles.count - 1 {
                    Divider().overlay(themeManager.borderSecondary)
                        .padding(.leading, 16)
                }
            }
        }
        .padding(.horizontal, 0)
        .padding(.vertical, 0)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    private var updateRow: some View {
        Button {
            if updateChecker.hasUpdate {
                showUpdateSheet = true
                return
            }
            Task {
                await updateChecker.check()
                if updateChecker.hasUpdate {
                    showUpdateSheet = true
                }
            }
        } label: {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: "arrow.triangle.2.circlepath", tint: themeManager.accentForeground)

                Text("check_updates".localized)
                    .font(.app(size: 16))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer()

                updateStatusView
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(sound: .scan))
        .disabled(updateChecker.state == .checking)
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateChecker.state {
        case .idle:
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.tertiary)
        case .checking:
            ProgressView()
                .scaleEffect(0.75)
        case .upToDate:
            Text("update_latest".localized)
                .font(.app(size: 13))
                .foregroundStyle(themeManager.textSecondary)
        case .available(let version, _):
            HStack(spacing: 4) {
                Text("v\(version)")
                    .font(.app(size: 13, weight: .semibold))
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(themeManager.accentForeground)
        case .failed(let message):
            Text(message)
                .font(.app(size: 11))
                .foregroundStyle(themeManager.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 150, alignment: .trailing)
        }
    }

    private var versionFooter: some View {
        VStack(spacing: 4) {
            Text("APP")
                .font(.app(size: 12, weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(themeManager.textTertiary)

            Text("v\(appVersion)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(themeManager.textTertiary.opacity(0.75))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var fontInlineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: "textformat", tint: themeManager.accentForeground)

                Text("font".localized)
                    .font(.app(size: 16))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer(minLength: 8)

                Text(currentFontLabel)
                    .font(.app(size: 12))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AppFontFamily.allCases) { family in
                        fontChip(family)
                    }
                }
                .padding(.horizontal, 1)
                .padding(.vertical, 1)
            }
            .trailingFade()

            systemFontRow
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 13)
    }

    private var currentFontLabel: String {
        if let custom = themeManager.customFontFamily { return custom }
        return themeManager.fontFamily.displayName
    }

    private var systemFontRow: some View {
        Button {
            showSystemFontPicker = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "character.cursor.ibeam")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                    .frame(width: 18)

                Text("system_font".localized)
                    .font(.app(size: 14))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer(minLength: 8)

                Text(themeManager.customFontFamily ?? "font_system".localized)
                    .font(.app(size: 12))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(themeManager.fillTertiary)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
    }

    private func fontChip(_ family: AppFontFamily) -> some View {
        let isSelected = themeManager.fontFamily == family && themeManager.customFontFamily == nil

        return Button {
            guard !isSelected else { return }
            themeManager.customFontFamily = nil
            themeManager.fontFamily = family
            SoundEffects.play(.tick)
        } label: {
            Text(family.titleKey.localized)
                .font(.appPreview(family, size: 14, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? themeManager.onAccent : themeManager.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    if isSelected {
                        Capsule().fill(themeManager.accentColor)
                    } else {
                        Color.clear
                            .liquidGlassSurface(cornerRadius: 999, clear: true, live: true, interactive: true)
                    }
                }
                .overlay {
                    Capsule()
                        .strokeBorder(themeManager.hairline(0.08), lineWidth: 0.6)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: 18))
    }

    private var soundCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    SettingsIconBadge(
                        systemName: soundEffects ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        tint: themeManager.accentColor
                    )

                    Text("sound_effects".localized)
                        .font(.app(size: 16))
                        .foregroundStyle(themeManager.textPrimary)

                    Spacer()

                    Toggle("", isOn: $soundEffects)
                        .labelsHidden()
                        .toggleStyle(SoundingToggleStyle())
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(themeManager.textSecondary)

                        Slider(value: $soundVolume, in: 0...1)
                            .tint(themeManager.accentColor)
                            .onChange(of: soundVolume) { _, newValue in
                                SoundEffects.setVolume(newValue)
                            }

                        Text("\(Int((soundVolume * 100).rounded()))%")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(themeManager.textSecondary)
                            .frame(width: 38, alignment: .trailing)
                    }

                    Text("sound_mode".localized)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(themeManager.textSecondary)
                        .padding(.top, 2)

                    HStack(spacing: 8) {
                        ForEach(SoundMode.allCases) { mode in
                            modeChip(mode)
                        }
                    }
                }
                .disabled(!soundEffects)
                .opacity(soundEffects ? 1 : 0.45)
                .animation(.easeInOut(duration: 0.2), value: soundEffects)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
    }

    private func modeChip(_ mode: SoundMode) -> some View {
        let isSelected = (SoundMode(rawValue: soundModeRaw) ?? .standard) == mode

        return Button {
            soundModeRaw = mode.rawValue
            SoundEffects.setMode(mode)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 4) {
                Text(mode.titleKey.localized)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(isSelected ? themeManager.onAccent : themeManager.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule().fill(themeManager.accentColor)
                } else {
                    Capsule().fill(Color.clear)
                        .cachedGlassHighlight(cornerRadius: 18)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(themeManager.hairline(0.08), lineWidth: 0.6)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: 16))
    }

    private var connectionsRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: "bolt.horizontal.fill", tint: themeManager.accentForeground)

                Text("download_connections".localized)
                    .font(.app(size: 16))
                    .foregroundStyle(themeManager.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer()

                Text("\(DownloadConnectionSettings.clamp(downloadConnections))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(themeManager.accentForeground)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(themeManager.accentColor.opacity(0.12)))
            }

            ConnectionLimitControl(
                value: $downloadConnections,
                accent: themeManager.accentColor
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var islandSettingsContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: "dot.radiowaves.left.and.right", tint: themeManager.accentForeground)

                VStack(alignment: .leading, spacing: 2) {
                    Text("live_island".localized)
                        .font(.app(size: 16))
                        .foregroundStyle(themeManager.textPrimary)
                    Text("live_island_desc".localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("", isOn: $islandSettings.isEnabled)
                    .labelsHidden()
                    .toggleStyle(SoundingToggleStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if islandSettings.isEnabled {
                VStack(spacing: 0) {
                    rowDivider(inset: 58)
                    islandToggleRow(
                        icon: "arrow.down.to.line",
                        title: "live_island_download".localized,
                        isOn: $islandSettings.showsDownload
                    )
                    rowDivider(inset: 58)
                    islandToggleRow(
                        icon: "signature",
                        title: "live_island_sign".localized,
                        isOn: $islandSettings.showsSign
                    )
                    rowDivider(inset: 58)
                    islandToggleRow(
                        icon: "lock.open",
                        title: "live_island_decrypt".localized,
                        isOn: $islandSettings.showsDecrypt
                    )
                    rowDivider(inset: 58)
                    islandToggleRow(
                        icon: "shippingbox",
                        title: "live_island_install".localized,
                        isOn: $islandSettings.showsInstall
                    )
                    rowDivider(inset: 58)
                    islandToggleRow(
                        icon: "app.badge",
                        title: "live_island_app".localized,
                        isOn: $islandSettings.showsApp
                    )
                }
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: islandSettings.isEnabled)
    }

    private func islandToggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            SettingsSoftBadge(systemName: icon, tint: themeManager.accentForeground)

            Text(title)
                .font(.app(size: 15))
                .foregroundStyle(themeManager.textPrimary)

            Spacer()

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(SoundingToggleStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var appearanceCoreCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    SettingsIconBadge(systemName: "circle.lefthalf.filled", tint: themeManager.accentForeground)

                    Text("theme".localized)
                        .font(.app(size: 16))
                        .foregroundStyle(themeManager.textPrimary)

                    Spacer(minLength: 8)

                    HStack(spacing: -5) {
                        paletteSwatch(themeManager.backgroundPrimary)
                        paletteSwatch(themeManager.surfacePrimary)
                        paletteSwatch(themeManager.fillPrimary)
                        paletteSwatch(themeManager.borderPrimary)
                        paletteSwatch(themeManager.textPrimary)
                        paletteSwatch(themeManager.accentColor)
                    }
                }

                themeSegmentedControl
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 14)

            rowDivider(inset: 16)

            cornerSection

            rowDivider(inset: 16)

            hdrColorRow
        }
    }

    private var hdrHintKey: String {
        if !HDRSupport.isAPIAvailable { return "hdr_color_requires_ios26" }
        if !HDRSupport.isDisplayCapable { return "hdr_color_unavailable" }
        return "hdr_color_hint"
    }

    private var hdrColorRow: some View {
        let usable = HDRSupport.isAvailable

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                SettingsSoftBadge(systemName: "sun.max.fill", tint: themeManager.accentForeground)

                Text("hdr_color".localized)
                    .font(.app(size: 15))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer()

                Toggle("", isOn: $themeManager.hdrColorEnabled)
                    .labelsHidden()
                    .toggleStyle(SoundingToggleStyle())
                    .disabled(!usable)
            }

            Text(hdrHintKey.localized)
                .font(.app(size: 11))
                .foregroundColor(usable ? themeManager.textSecondary : .orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 38)

            if usable && themeManager.hdrColorEnabled {
                let strength = themeManager.hdrStrength

                HStack(spacing: 10) {
                    Text("1.0×")
                        .font(.app(size: 11))
                        .foregroundColor(themeManager.textTertiary)

                    Slider(value: $themeManager.hdrStrength, in: 0...1.6, step: 0.1)
                        .tint(themeManager.accentColor)

                    Text(String(format: "%.1f×", 1 + strength))
                        .font(.app(size: 11, weight: .medium))
                        .foregroundColor(themeManager.textSecondary)
                        .frame(width: 40, alignment: .trailing)
                }
                .padding(.leading, 38)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var themeSegmentedControl: some View {
        HStack(spacing: 3) {
            ForEach(AppTheme.allCases, id: \.self) { theme in
                let isSelected = themeManager.selectedTheme == theme

                Button {
                    guard !isSelected else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        themeManager.selectedTheme = theme
                    }
                    SoundEffects.play(.sparkle)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: themeSymbol(theme))
                            .font(.system(size: 11, weight: .semibold))
                        Text(theme.displayName)
                            .font(.app(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(isSelected ? themeManager.onAccent : themeManager.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            themeManager.accentColor.opacity(0.86).hdrAccent,
                                            themeManager.accentColor.hdrAccent
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .shadow(color: themeManager.accentColor.hdrGlow.opacity(0.32), radius: 5, x: 0, y: 2)
                                .matchedGeometryEffect(id: "theme-selection", in: themeSelectionNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background {
            Color.clear
                .liquidGlassSurface(cornerRadius: 13, live: true, interactive: false, showsRim: false)
        }
    }

    private func themeSymbol(_ theme: AppTheme) -> String {
        switch theme {
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    private var cornerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("corner_style".localized)
                    .font(.app(size: 15))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer(minLength: 8)

                Text(String(format: "×%.2f", themeManager.cornerScale))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(themeManager.accentForeground)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(themeManager.accentColor.opacity(0.12)))
            }

            cornerCustomControls
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var cornerCustomControls: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: cornerPreviewRadius, style: .continuous)
                .fill(themeManager.accentColor.opacity(0.16))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerPreviewRadius, style: .continuous)
                        .strokeBorder(themeManager.accentColor.opacity(0.5), lineWidth: 1)
                }
                .frame(width: 26, height: 26)
                .animation(.easeOut(duration: 0.15), value: themeManager.cornerScale)

            Slider(
                value: $themeManager.cornerScale,
                in: AppCorner.minScale...AppCorner.maxScale,
                step: 0.05
            )
            .tint(themeManager.accentColor)

            Image(systemName: "app")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(themeManager.textSecondary)
        }
    }

    private var cornerPreviewRadius: CGFloat {
        min(11, max(2, 2 + themeManager.cornerScale * 6))
    }

    private var colorSlotCard: some View {
        card {
            HStack(spacing: 10) {
                SettingsIconBadge(systemName: "paintpalette.fill", tint: themeManager.accentForeground)

                VStack(alignment: .leading, spacing: 2) {
                    Text("color".localized)
                        .font(.app(size: 16))
                        .foregroundStyle(themeManager.textPrimary)

                    Text("color_customize_hint".localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                if hasAnyCustomColor {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            themeManager.resetAllColors()
                        }
                        SoundEffects.play(.tick)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 9, weight: .bold))
                            Text("reset".localized)
                                .font(.app(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.red)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.red.opacity(0.12)))
                    }
                    .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            rowDivider(inset: 16)

            ForEach(ThemeColorSlot.allCases) { slot in
                colorRow(slot)

                if slot != .text {
                    rowDivider(inset: 16)
                }
            }
        }
    }

    private var hasAnyCustomColor: Bool {
        ThemeColorSlot.allCases.contains { themeManager.isCustomized($0) }
    }

    private func colorRow(_ slot: ThemeColorSlot) -> some View {
        let isCustomized = themeManager.isCustomized(slot)

        return HStack(spacing: 8) {
            Text(slot.titleKey.localized)
                .font(.app(size: 15))
                .foregroundColor(themeManager.textPrimary)

            Spacer(minLength: 8)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    themeManager.resetColor(slot)
                }
                SoundEffects.play(.tick)
            } label: {
                Text("reset".localized)
                    .font(.app(size: 12, weight: .medium))
                    .foregroundColor(isCustomized ? themeManager.accentForeground : themeManager.textTertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(isCustomized ? themeManager.accentColor.opacity(0.10) : Color.clear)
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
            .disabled(!isCustomized)
            .accessibilityLabel("reset".localized + " " + slot.titleKey.localized)

            ColorPicker("", selection: Binding(
                get: { themeManager.color(for: slot) },
                set: { newValue in
                    themeManager.setColor(newValue, for: slot)
                }
            ), supportsOpacity: false)
            .labelsHidden()
            .accessibilityLabel(slot.titleKey.localized)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func paletteSwatch(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 16, height: 16)
            .overlay(
                Circle()
                    .strokeBorder(themeManager.hairline(0.18), lineWidth: 0.5)
            )
    }

    private func tabBarStyleItem(style: TabBarStyle) -> some View {
        Button(action: {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                tabBarStyleManager.currentStyle = style
            }
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
        }) {
            HStack(alignment: .center, spacing: 16) {
                tabBarStylePreview(style: style)

                VStack(alignment: .leading, spacing: 6) {
                    Text(style.name)
                        .font(.app(size: 17, weight: .semibold))
                        .foregroundColor(themeManager.textPrimary)
                        .lineLimit(1)

                    Text(styleDescription(for: style))
                        .font(.app(size: 13))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(themeManager.accentForeground)
                    .opacity(tabBarStyleManager.currentStyle == style ? 1 : 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle(), sound: .tick)
    }

    private func styleDescription(for style: TabBarStyle) -> String {
        switch style {
        case .systemDefault:
            return "tab_style_default_desc".localized
        case .floatingCard:
            return "tab_style_floating_desc".localized
        }
    }

    private enum TabBarPreviewMetrics {
        static let width: CGFloat = 180
    }

    @ViewBuilder
    private func tabBarStylePreview(style: TabBarStyle) -> some View {
        switch style {
        case .systemDefault:
            HStack(spacing: 0) {
                ForEach(tabOrder.order, id: \.self) { tab in
                    tabBarPreviewItem(tab: tab, iconSize: 15, titleSize: 8, spacing: 3)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)
            .frame(width: TabBarPreviewMetrics.width)
            .background(
                themeManager.surfaceSecondary,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(themeManager.hairline(0.14), lineWidth: 0.5)
            )

        case .floatingCard:
            HStack(spacing: 7) {
                HStack(spacing: 0) {
                    ForEach(tabOrder.order.filter { $0 != .search }, id: \.self) { tab in
                        tabBarPreviewItem(tab: tab, iconSize: 13, titleSize: 7, spacing: 2)
                            .frame(width: 26)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 7)
                .background(themeManager.surfaceSecondary, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(themeManager.hairline(0.14), lineWidth: 0.5)
                )

                Circle()
                    .fill(themeManager.surfaceSecondary)
                    .frame(width: 34, height: 34)
                    .overlay(
                        Circle()
                            .strokeBorder(themeManager.hairline(0.14), lineWidth: 0.5)
                    )
                    .overlay(
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(themeManager.textSecondary)
                    )
            }
            .padding(.horizontal, 12)
            .frame(width: TabBarPreviewMetrics.width)
        }
    }

    private func tabBarPreviewItem(tab: TabEnum, iconSize: CGFloat, titleSize: CGFloat, spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            Image(systemName: tab.icon)
                .font(.system(size: iconSize, weight: .medium))
            Text(tab.title)
                .font(.app(size: titleSize, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .foregroundStyle(tab == .settings ? themeManager.accentForeground : themeManager.textSecondary)
    }

    private var iconGridContent: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3),
            spacing: 18
        ) {
            ForEach(allIcons) { icon in
                iconItem(icon: icon)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
    }

    private var floatingTabBarSettingsContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text("floating_tabbar_customize".localized)
                    .font(.app(size: 15, weight: .semibold))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                Button(action: {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        tabBarStyleManager.resetFloatingConfig()
                    }
                    SoundEffects.play(.tap)
                    let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                    impactFeedback.impactOccurred()
                }) {
                    Text("reset".localized)
                        .font(.app(size: 14, weight: .medium))
                        .foregroundColor(themeManager.accentForeground)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            VStack(spacing: 16) {
                sliderRow(
                    title: "floating_tabbar_horizontal_padding".localized,
                    value: Binding(
                        get: { tabBarStyleManager.floatingConfig.horizontalPadding },
                        set: { tabBarStyleManager.floatingConfig.horizontalPadding = $0 }
                    ),
                    minValue: FloatingTabBarConfig.minHorizontalPadding,
                    maxValue: FloatingTabBarConfig.maxHorizontalPadding,
                    unit: "pt"
                )

                Divider().overlay(themeManager.borderSecondary)

                sliderRow(
                    title: "floating_tabbar_bottom_offset".localized,
                    value: Binding(
                        get: { tabBarStyleManager.floatingConfig.bottomOffset },
                        set: { tabBarStyleManager.floatingConfig.bottomOffset = $0 }
                    ),
                    minValue: FloatingTabBarConfig.minBottomOffset,
                    maxValue: FloatingTabBarConfig.maxBottomOffset,
                    unit: "pt"
                )

                Divider().overlay(themeManager.borderSecondary)

                sliderRow(
                    title: "floating_tabbar_height".localized,
                    value: Binding(
                        get: { tabBarStyleManager.floatingConfig.height },
                        set: { tabBarStyleManager.floatingConfig.height = $0 }
                    ),
                    minValue: FloatingTabBarConfig.minHeight,
                    maxValue: FloatingTabBarConfig.maxHeight,
                    unit: "pt"
                )

                Divider().overlay(themeManager.borderSecondary)

                sliderRow(
                    title: "floating_tabbar_corner_radius".localized,
                    value: Binding(
                        get: { tabBarStyleManager.floatingConfig.cornerRadius },
                        set: { tabBarStyleManager.floatingConfig.cornerRadius = $0 }
                    ),
                    minValue: FloatingTabBarConfig.minCornerRadius,
                    maxValue: FloatingTabBarConfig.maxCornerRadius,
                    unit: "pt"
                )
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<CGFloat>,
        minValue: CGFloat,
        maxValue: CGFloat,
        unit: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.app(size: 14))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                Text(String(format: "%.0f %@", value.wrappedValue, unit))
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundColor(themeManager.accentForeground)
            }

            Slider(value: value, in: minValue...maxValue, step: 1)
                .tint(themeManager.accentColor)
        }
    }

    private var tabOrderRow: some View {
        NavigationLink(destination: TabOrderSettingsView().environmentObject(themeManager)) {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: "square.grid.2x2.fill", tint: themeManager.accentForeground)

                Text("tab_order_title".localized)
                    .font(.app(size: 16))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(sound: .tick))
    }

    private var sourceBrowserRow: some View {
        NavigationLink(destination: SourceBrowserView()) {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: "chevron.left.forwardslash.chevron.right", tint: themeManager.accentForeground)

                Text("source_browser".localized)
                    .font(.app(size: 16))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(sound: .tick))
    }

    private var languageRow: some View {
        Menu {
            Picker("language".localized, selection: languageSelection) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.nativeName).tag(language)
                }
            }
        } label: {
            HStack(spacing: 12) {
                SettingsGlyphBadge(glyph: languageManager.currentLanguage.flag, tint: themeManager.accentColor)

                Text("language".localized)
                    .font(.app(size: 16))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer()

                Text(languageManager.currentLanguage.nativeName)
                    .font(.app(size: 13))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(sound: .tick))
    }

    private var languageSelection: Binding<AppLanguage> {
        Binding(
            get: { languageManager.currentLanguage },
            set: { newValue in
                guard newValue != languageManager.currentLanguage else { return }
                languageManager.setLanguage(newValue)
                SoundEffects.play(.tick)
            }
        )
    }

    @ViewBuilder
    private func iconItem(icon: AltIcon) -> some View {
        let isSelected = icon.key == nil ? currentIcon == nil : currentIcon == icon.key
        let isPending = pendingIconID == icon.id

        Button {
            guard !isSelected, pendingIconID == nil else { return }
            pendingIconID = icon.id

            AppIconManager.shared.setAlternateIconName(icon.key) { success, error in
                DispatchQueue.main.async {
                    pendingIconID = nil
                    if success {
                        currentIcon = AppIconManager.shared.currentAlternateIconName
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } else {
                        iconErrorMessage = error?.localizedDescription ?? "icon_set_failed_desc".localized
                        showingIconError = true
                    }
                }
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Image(uiImage: icon.image)
                    .appIconStyle(size: 62)
                    .overlay(
                        RoundedRectangle(cornerRadius: 62 * 0.2237, style: .continuous)
                            .stroke(isSelected ? themeManager.accentColor : Color.clear, lineWidth: 2.5)
                    )
                    .shadow(
                        color: isSelected ? themeManager.accentColor.opacity(0.45) : Color.clear,
                        radius: 8,
                        x: 0,
                        y: 3
                    )
                    .opacity(isPending ? 0.45 : 1)

                if isPending {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .frame(width: 62, height: 62)
                }

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, themeManager.accentColor)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .offset(x: 4, y: 4)
                }
            }
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

struct SettingsIconBadge: View {
    let systemName: String
    var tint: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .liquidGlassActionRounded(cornerRadius: size * 0.31, tint: tint.opacity(0.18))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                    .strokeBorder(.white.opacity(0.20), lineWidth: 0.6)
            }
            .shadow(color: tint.hdrGlow.opacity(0.4), radius: 5, x: 0, y: 2)
    }
}

struct SettingsGlyphBadge: View {
    let glyph: String
    var tint: Color
    var size: CGFloat = 30

    var body: some View {
        Text(glyph)
            .font(.system(size: size * 0.52))
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                    .fill(tint.opacity(0.16))
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                    .strokeBorder(tint.opacity(0.20), lineWidth: 0.6)
            }
    }
}

struct SettingsSoftBadge: View {
    let systemName: String
    var tint: Color
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .liquidGlassActionRounded(cornerRadius: size * 0.32, tint: tint.opacity(0.15))
    }
}

struct SettingsRowPressStyle: ButtonStyle {
    var cornerRadius: CGFloat = 16
    var highlight: Color = Color.primary.opacity(0.05)
    var sound: UISound? = nil
    var scales: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(configuration.isPressed ? highlight : Color.clear)
                    .padding(.horizontal, scales ? 0 : 4)
                    .padding(.vertical, scales ? 0 : 2)
            }
            .scaleEffect(scales && configuration.isPressed ? 0.988 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed, let sound {
                    SoundEffects.play(sound)
                }
            }
    }
}

extension SettingsView {
    @ViewBuilder
    private func sectionContent(_ section: SettingsSection) -> some View {
        switch section {
        case .account:
            settingsSection("account") {
                accountHeaderSection
            }
        case .appearance:
            settingsSection("appearance") {
                appearanceCoreCard
            }
        case .colorSlots:
            colorSlotCard
        case .general:
            settingsSection("general") {
                card {
                    fontInlineSection
                    rowDivider(inset: 16)
                    languageRow
                    rowDivider(inset: 58)
                    tabOrderRow
                }
            }
        case .tabBar:
            settingsSection("section_tabbar") {
                VStack(spacing: 10) {
                    card {
                        tabBarRowContent
                    }

                    if tabBarStyleManager.currentStyle == .floatingCard {
                        card {
                            floatingTabBarSettingsContent
                        }
                    }
                }
            }
        case .sound:
            settingsSection("section_sound") {
                soundCard
            }
        case .island:
            settingsSection("live_island") {
                card {
                    islandSettingsContent
                }
            }
        case .download:
            settingsSection("download") {
                card {
                    connectionsRow
                }
            }
        case .serial:
            settingsSection("脱壳") {
                card {
                    deviceIdentityRow
                }
            }
        case .icon:
            settingsSection("icon") {
                card {
                    iconGridContent
                }
            }
        case .about:
                        settingsSection("about") {
                            VStack(spacing: 10) {
                                card {
                                    updateRow
                                }
                                card {
                                    sourceBrowserRow
                                }
                            }
                        }
        }
    }

    private func settingsSection<Content: View>(_ titleKey: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(titleKey.localized)
                .font(.app(size: 12, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(themeManager.textTertiary)
                .padding(.leading, 6)

            content()
        }
    }

    private var deviceIdentityRow: some View {
        Button {
            showDeviceIdentitySheet = true
        } label: {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: "simcard.fill", tint: themeManager.accentForeground)
                VStack(alignment: .leading, spacing: 2) {
                    Text("设备序列号 · 脱壳")
                        .font(.app(size: 16))
                        .foregroundStyle(themeManager.textPrimary)
                    Text("iOS 26+ 的 UUID 通用授权，靠它换个性化授权")
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                }
                Spacer()
                Text(DeviceSerial.resolve() ?? "未设置")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DeviceSerial.resolve() == nil ? Color.red : themeManager.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(themeManager.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(sound: .tick))
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .liquidGlassSurface(cornerRadius: AppCorner.r(20), solid: true, showsRim: !themeManager.isDarkMode)
        .fluentCardOutline(cornerRadius: AppCorner.r(20), accent: themeManager.accentColor)
    }

    private func rowDivider(inset: CGFloat) -> some View {
        LinearGradient(
            colors: [
                themeManager.borderSecondary.opacity(0),
                themeManager.borderSecondary.opacity(0.9),
                themeManager.borderSecondary.opacity(0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(height: 0.5)
        .padding(.leading, inset)
    }
}

struct FluentPointerEffect: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content
                .hoverEffect(.highlight)
        } else {
            content
        }
    }
}

extension View {
    func fluentCardOutline(cornerRadius: CGFloat, accent: Color) -> some View {
        modifier(FluentCardOutlineModifier(cornerRadius: cornerRadius))
    }
}

struct HideTopScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(nil, for: .top)
        } else {
            content
        }
    }
}

struct FluentCardOutlineModifier: ViewModifier {    @Environment(\.colorScheme) private var colorScheme

    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay {
                if colorScheme != .dark {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.05), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
            .modifier(FluentPointerEffect(cornerRadius: cornerRadius))
    }
}

extension View {
    func trailingFade(_ width: CGFloat = 18) -> some View {
        mask {
            HStack(spacing: 0) {
                Rectangle().fill(Color.black)
                LinearGradient(
                    colors: [.black, .black.opacity(0)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: width)
            }
        }
    }
}
