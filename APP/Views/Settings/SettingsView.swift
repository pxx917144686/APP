import SwiftUI
import UIKit
import Foundation

struct SettingsView: View {
    @State private var currentIcon = AppIconManager.shared.currentAlternateIconName
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var appStore: AppStore
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager
    @ObservedObject private var tabOrder = TabOrderStore.shared

    @AppStorage("APP.userTintColor") private var selectedColorHex: String = "#007AFF"
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @State private var showingIconError = false
    @State private var iconErrorMessage = ""
    @State private var pendingIconID: String?
    @State private var showAccountSheet = false
    @State private var showUpdateSheet = false
    @State private var cachedIcons: [AltIcon] = []

    private var allIcons: [AltIcon] { cachedIcons }

    @AppStorage(SoundEffects.enabledKey) private var soundEffects = true
    @ObservedObject private var islandSettings = IslandSettings.shared
    @AppStorage(DownloadConnectionSettings.key) private var downloadConnections = DownloadConnectionSettings.fallback

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidGlassBackdrop()
                    .environmentObject(themeManager)
                    .ignoresSafeArea()

                ScrollView {
                VStack(spacing: 20) {
                    accountHeaderSection

                    VStack(spacing: 0) {
                        appearanceRow
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    VStack(spacing: 0) {
                        languageRow

                        Divider().overlay(themeManager.borderSecondary)
                            .padding(.leading, 56)

                        tabOrderRow
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    VStack(spacing: 0) {
                        tabBarRowContent
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    if tabBarStyleManager.currentStyle == .floatingCard {
                        VStack(spacing: 0) {
                            floatingTabBarSettingsContent
                        }
                        .liquidGlassSurface(cornerRadius: AppCorner.r(16))
                    }

                    VStack(spacing: 0) {
                        soundRow
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    VStack(spacing: 0) {
                        islandSettingsContent
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    VStack(spacing: 0) {
                        connectionsRow
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    VStack(spacing: 0) {
                        iconGridContent
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    VStack(spacing: 0) {
                        updateRow
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    VStack(spacing: 0) {
                        sourceBrowserRow
                    }
                    .liquidGlassSurface(cornerRadius: AppCorner.r(16))

                    versionFooter
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
                }
                .background(Color.clear)
            }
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
            .sheet(isPresented: $showAccountSheet) {
                AccountSheetView()
                    .environmentObject(appStore)
                    .environmentObject(themeManager)
            }
            .sheet(isPresented: $showUpdateSheet) {
                UpdateSheet(checker: updateChecker)
                    .environmentObject(themeManager)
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
            if let account = appStore.selectedAccount {
                HStack(spacing: 16) {
                    ZStack {
                        AccountAvatarButton(size: 64)

                        Circle()
                            .stroke(themeManager.accentColor.opacity(0.3), lineWidth: 2)
                            .frame(width: 72, height: 72)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(account.fullName.isEmpty ? account.email : account.fullName)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(themeManager.textPrimary)
                            .lineLimit(1)

                        if !account.fullName.isEmpty {
                            Text(account.email)
                                .font(.subheadline)
                                .foregroundColor(themeManager.textSecondary)
                                .lineLimit(1)
                        }

                        HStack(spacing: 6) {
                            Text(flag(country: account.countryCode))
                                .font(.caption)
                            Text(countryName(account.countryCode))
                                .font(.caption)
                                .foregroundColor(themeManager.textSecondary)
                        }
                        .padding(.top, 2)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.6))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 16) {
                    Text("👤")
                        .font(.system(size: 64))
                        .frame(width: 64, height: 64)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("sign_in_apple_id".localized)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(themeManager.textPrimary)

                        Text("sign_in_apple_id_desc".localized)
                            .font(.subheadline)
                            .foregroundColor(themeManager.textSecondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.6))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(ScaleButtonStyle())
        .liquidGlassSurface(cornerRadius: AppCorner.r(16))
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

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .environmentObject(ThemeManager.shared)
            .environmentObject(AppStore.this)
            .environmentObject(TabBarStyleManager.shared)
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
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(themeManager.accentColor))

                Text("check_updates".localized)
                    .font(.system(size: 16))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                updateStatusView
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain, sound: .tap)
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
                .font(.system(size: 13))
                .foregroundStyle(themeManager.textSecondary)
        case .available(let version, _):
            HStack(spacing: 4) {
                Text("v\(version)")
                    .font(.system(size: 13, weight: .semibold))
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(themeManager.accentColor)
        case .failed(let message):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(themeManager.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 150, alignment: .trailing)
        }
    }

    private var versionFooter: some View {
        VStack(spacing: 3) {
            Text("APP")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)

            Text("v\(appVersion)")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(themeManager.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private var soundRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(themeManager.accentColor))

            Text("sound_effects".localized)
                .font(.system(size: 16))
                .foregroundColor(themeManager.textPrimary)

            Spacer()

            Toggle("", isOn: $soundEffects)
                .labelsHidden()
                .toggleStyle(SoundingToggleStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var connectionsRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "bolt.horizontal.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(themeManager.accentColor))

                Text("download_connections".localized)
                    .font(.system(size: 16))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                Text("\(DownloadConnectionSettings.clamp(downloadConnections))")
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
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
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(themeManager.accentColor))

                VStack(alignment: .leading, spacing: 2) {
                    Text("live_island".localized)
                        .font(.system(size: 16))
                        .foregroundColor(themeManager.textPrimary)
                    Text("live_island_desc".localized)
                        .font(.caption)
                        .foregroundColor(themeManager.textSecondary)
                }

                Spacer()

                Toggle("", isOn: $islandSettings.isEnabled)
                    .labelsHidden()
                    .toggleStyle(SoundingToggleStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            VStack(spacing: 0) {
                Divider().overlay(themeManager.borderSecondary).padding(.leading, 56)
                islandToggleRow(
                    icon: "arrow.down.to.line",
                    title: "live_island_download".localized,
                    isOn: $islandSettings.showsDownload
                )
                Divider().overlay(themeManager.borderSecondary).padding(.leading, 56)
                islandToggleRow(
                    icon: "signature",
                    title: "live_island_sign".localized,
                    isOn: $islandSettings.showsSign
                )
                Divider().overlay(themeManager.borderSecondary).padding(.leading, 56)
                islandToggleRow(
                    icon: "lock.open",
                    title: "live_island_decrypt".localized,
                    isOn: $islandSettings.showsDecrypt
                )
                Divider().overlay(themeManager.borderSecondary).padding(.leading, 56)
                islandToggleRow(
                    icon: "shippingbox",
                    title: "live_island_install".localized,
                    isOn: $islandSettings.showsInstall
                )
                Divider().overlay(themeManager.borderSecondary).padding(.leading, 56)
                islandToggleRow(
                    icon: "app.badge",
                    title: "live_island_app".localized,
                    isOn: $islandSettings.showsApp
                )
            }
            .disabled(!islandSettings.isEnabled)
            .opacity(islandSettings.isEnabled ? 1 : 0.45)
        }
    }

    private func islandToggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(themeManager.accentColor)
                .frame(width: 28, height: 28)

            Text(title)
                .font(.system(size: 15))
                .foregroundColor(themeManager.textPrimary)

            Spacer()

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(SoundingToggleStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var appearanceRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(themeManager.accentColor)
                    )

                Text("appearance".localized)
                    .font(.system(size: 16))
                    .foregroundColor(themeManager.textPrimary)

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
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            HStack(spacing: 8) {
                ForEach(AppTheme.allCases, id: \.self) { theme in
                    Button(action: {
                        let impactMed = UIImpactFeedbackGenerator(style: .light)
                        impactMed.impactOccurred()
                        themeManager.selectedTheme = theme
                    }) {
                        Text(theme.displayName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(themeManager.selectedTheme == theme ? .white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(themeManager.selectedTheme == theme ? themeManager.accentColor : themeManager.fillSecondary)
                            )
                    }
                    .buttonStyle(PlainButtonStyle(), sound: .tick)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            Divider().overlay(themeManager.borderSecondary)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text("corner_style".localized)
                        .font(.system(size: 15))
                        .foregroundColor(themeManager.textPrimary)

                    Spacer(minLength: 8)

                    Text(String(format: "×%.2f", themeManager.cornerScale))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundColor(themeManager.accentColor)
                }

                cornerCustomControls
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().overlay(themeManager.borderSecondary)

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $themeManager.graphicsAcceleration) {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 12))
                            .foregroundColor(themeManager.textSecondary)

                        Text("graphics_acceleration".localized)
                            .font(.system(size: 15))
                            .foregroundColor(themeManager.textPrimary)
                    }
                }
                .disabled(!MetalBackdropSupport.isAvailable)

                Text(
                    MetalBackdropSupport.isAvailable
                        ? "graphics_acceleration_hint".localized
                        : "graphics_acceleration_unavailable".localized
                )
                .font(.system(size: 11))
                .foregroundColor(MetalBackdropSupport.isAvailable ? themeManager.textSecondary : .orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 20)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().overlay(themeManager.borderSecondary)

            colorSection
        }
    }

    private var cornerCustomControls: some View {
        HStack(spacing: 12) {
            Image(systemName: "square")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(themeManager.textSecondary)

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
        .padding(.top, 2)
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(themeManager.accentColor)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Circle()
                                .strokeBorder(themeManager.hairline(0.2), lineWidth: 1)
                        )

                    Text("🎨")
                        .font(.system(size: 14))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("color".localized)
                        .font(.system(size: 16))
                        .foregroundColor(themeManager.textPrimary)

                    Text("color_customize_hint".localized)
                        .font(.system(size: 11))
                        .foregroundColor(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(ColorPreset.all) { preset in
                        Button {
                            themeManager.applyPreset(preset)
                        } label: {
                            let palette = preset.palette(isDark: themeManager.isDarkMode)
                            let isActive = themeManager.activePresetID == preset.id

                            VStack(spacing: 5) {
                                ZStack {
                                    HStack(spacing: 0) {
                                        Color(hex: preset.light.background)
                                        Color(hex: preset.dark.background)
                                    }
                                    .frame(width: 36, height: 36)

                                    HStack(spacing: 2) {
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .fill(Color(hex: preset.light.surface))
                                            .frame(width: 12, height: 14)
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .fill(Color(hex: preset.dark.surface))
                                            .frame(width: 12, height: 14)
                                    }
                                    .offset(y: -3)

                                    VStack(spacing: 0) {
                                        Spacer(minLength: 0)
                                        Rectangle()
                                            .fill(Color(hex: palette.accent))
                                            .frame(height: 4)
                                    }
                                }
                                .frame(width: 36, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isActive ? themeManager.accentColor : themeManager.hairline(0.16),
                                                      lineWidth: isActive ? 2 : 1)
                                )

                                Text(preset.name)
                                    .font(.system(size: 9, weight: isActive ? .semibold : .regular))
                                    .foregroundColor(isActive ? themeManager.accentColor : themeManager.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(width: 64)
                        }
                        .buttonStyle(PlainButtonStyle(), sound: .tick)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }

            Divider().overlay(themeManager.borderSecondary)
                .padding(.top, 6)

            ForEach(ThemeColorSlot.allCases) { slot in
                colorRow(slot)

                if slot != .text {
                    Divider().overlay(themeManager.borderSecondary)
                }
            }

            if hasAnyCustomColor {
                Divider().overlay(themeManager.borderSecondary).padding(.leading, 56)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        themeManager.resetAllColors()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .semibold))
                        Text("reset".localized)
                            .font(.system(size: 15))
                        Spacer()
                    }
                    .foregroundColor(.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle(), sound: .tick)
            }
        }
        .padding(.bottom, 4)
    }

    private var hasAnyCustomColor: Bool {
        ThemeColorSlot.allCases.contains { themeManager.isCustomized($0) }
    }

    private func colorRow(_ slot: ThemeColorSlot) -> some View {
        let isCustomized = themeManager.isCustomized(slot)

        return HStack(spacing: 8) {
            Text(slot.titleKey.localized)
                .font(.system(size: 15))
                .foregroundColor(themeManager.textPrimary)

            Spacer(minLength: 8)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    themeManager.resetColor(slot)
                }
            } label: {
                Text("reset".localized)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(themeManager.textPrimary)
                    .opacity(isCustomized ? 0.9 : 0.5)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(isCustomized ? themeManager.subtleFill(0.10) : Color.clear)
                    )
                    .overlay(
                        Capsule().strokeBorder(themeManager.hairline(isCustomized ? 0.16 : 0.08),
                                               lineWidth: 0.8)
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(PlainButtonStyle(), sound: .tick)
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
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(themeManager.textPrimary)
                        .lineLimit(1)

                    Text(styleDescription(for: style))
                        .font(.system(size: 13))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(themeManager.accentColor)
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
                    .fill(themeManager.accentColor)
                    .frame(width: 34, height: 34)
                    .overlay(
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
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
                .font(.system(size: titleSize, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .foregroundStyle(tab == .settings ? themeManager.accentColor : themeManager.textSecondary)
    }

    private var iconGridContent: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(allIcons) { icon in
                iconItem(icon: icon)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
    }

    private var floatingTabBarSettingsContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text("floating_tabbar_customize".localized)
                    .font(.system(size: 15, weight: .semibold))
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
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(themeManager.accentColor)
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
                    .font(.system(size: 14))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                Text(String(format: "%.0f %@", value.wrappedValue, unit))
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundColor(themeManager.accentColor)
            }

            Slider(value: value, in: minValue...maxValue, step: 1)
                .tint(themeManager.accentColor)
        }
    }

    private var tabOrderRow: some View {
        NavigationLink(destination: TabOrderSettingsView().environmentObject(themeManager)) {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(themeManager.accentColor)
                    .frame(width: 28, height: 28)

                Text("tab_order_title".localized)
                    .font(.system(size: 16))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle(), sound: .tick)
    }

    private var sourceBrowserRow: some View {
        NavigationLink(destination: SourceBrowserView()) {
            HStack(spacing: 12) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(themeManager.accentColor)
                    .frame(width: 28, height: 28)

                Text("source_browser".localized)
                    .font(.system(size: 16))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle(), sound: .tick)
    }

    private var languageRow: some View {
        NavigationLink(destination: LanguageSettingsView().environmentObject(themeManager)) {
            HStack(spacing: 12) {
                Text(LanguageManager.shared.currentLanguage.flag)
                    .font(.system(size: 18))
                    .frame(width: 28, height: 28)

                Text("language".localized)
                    .font(.system(size: 16))
                    .foregroundColor(themeManager.textPrimary)

                Spacer()

                Text(LanguageManager.shared.currentLanguage.nativeName)
                    .font(.system(size: 14))
                    .foregroundColor(themeManager.textSecondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle(), sound: .tick)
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
                    .appIconStyle()
                    .overlay(
                        RoundedRectangle(cornerRadius: 14.3, style: .continuous)
                            .stroke(isSelected ? themeManager.accentColor : Color.clear, lineWidth: 2.5)
                    )
                    .opacity(isPending ? 0.45 : 1)

                if isPending {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .frame(width: 64, height: 64)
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
