import SwiftUI
import UIKit
import Foundation

private enum SettingsSection: Int, CaseIterable, Identifiable {
    case account
    case appearance
    case general
    case tabBar
    case tabOrder
    case sound
    case island
    case download
    case icon
    case about

    var id: Int { rawValue }

    var topSpacing: CGFloat { 22 }
}

struct SettingsView: View {
    @State private var currentIcon = AppIconManager.shared.currentAlternateIconName
    @Environment(ThemeManager.self) private var themeManager
    @EnvironmentObject private var appStore: AppStore
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager
    @ObservedObject private var tabOrder = TabOrderStore.shared
    @ObservedObject private var languageManager = LanguageManager.shared

    @ObservedObject private var updateChecker = UpdateChecker.shared
    @State private var showingIconError = false
    @State private var iconErrorMessage = ""
    @State private var pendingIconID: String?
    @State private var showAccountSheet = false
    @State private var showUpdateSheet = false
    @State private var showSystemFontPicker = false
    @State private var cachedIcons: [AltIcon] = []
    @State private var scrollTracker = ScrollVelocityTracker()
    @State private var presetDeckExpanded = false

    private var allIcons: [AltIcon] {
        cachedIcons.isEmpty ? Self.builtinIcons : cachedIcons
    }

    private static let builtinIcons = AppIconView.getAllIconsFromFolder()

    @ObservedObject private var islandSettings = IslandSettings.shared
    @State private var showDeviceIdentitySheet = false
    @State private var resolvedSerial: String?

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidGlassBackdrop()
                    .environment(themeManager)
                    .ignoresSafeArea()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(SettingsSection.allCases.enumerated()), id: \.element) { index, section in
                            sectionContent(section)
                                .padding(.top, section.topSpacing)
                        }

                        versionFooter
                            .padding(.top, 22)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .modifier(ScrollOffsetObserver(tracker: scrollTracker))
                .modifier(FastScrollEnvironment(tracker: scrollTracker))
                .coordinateSpace(name: "settingsScroll")
                .safeAreaInset(edge: .top, spacing: 0) {
                    GlassNavigationHeader(title: "")
                        .glassTopBackground()
                }
                .modifier(HideTopScrollEdgeEffect())
                .background(Color.clear)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarHidden(true)
            .onAppear {
                currentIcon = AppIconManager.shared.currentAlternateIconName
                if cachedIcons.isEmpty {
                    cachedIcons = AppIconView.getAllIconsFromFolder()
                }
                resolvedSerial = DeviceSerial.resolve()
            }
            .sheet(isPresented: $showDeviceIdentitySheet, onDismiss: {
                resolvedSerial = DeviceSerial.resolve()
            }) {
                DeviceIdentityView()
                    .environment(themeManager)
            }
            .sheet(isPresented: $showAccountSheet) {
                AccountSheetView()
                    .environmentObject(appStore)
                    .environment(themeManager)
            }
            .sheet(isPresented: $showUpdateSheet) {
                UpdateSheet(checker: updateChecker)
                    .environment(themeManager)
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

                        if !account.countryCode.isEmpty {
                            HStack(spacing: 5) {
                                Text(flag(country: account.countryCode))
                                    .font(.system(size: 11))
                                Text(countryName(account.countryCode))
                                    .font(.app(size: 11, weight: .medium))
                                    .foregroundStyle(themeManager.textSecondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(themeManager.fillTertiary))
                        }
                    }
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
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
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                            )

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
        .liquidGlassSurface(cornerRadius: AppCorner.r(20), clear: true, live: false, interactive: false, solid: true, showsRim: !themeManager.isDarkMode)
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
        if let name = LanguageManager.shared.locale.localizedString(forRegionCode: code), !name.isEmpty {
            return name
        }
        return code.uppercased()
    }
}

extension SettingsView {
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
        HStack(spacing: 8) {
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

            if themeManager.customFontFamily != nil {
                Button {
                    themeManager.customFontFamily = nil
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                        .frame(width: 38, height: 38)
                        .background {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(themeManager.fillTertiary)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
                .accessibilityLabel("font_clear_custom".localized)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: themeManager.customFontFamily)
    }

    private func fontChip(_ family: AppFontFamily) -> some View {
        let isSelected = themeManager.fontFamily == family && themeManager.customFontFamily == nil

        return Button {
            guard !isSelected else { return }
            if themeManager.customFontFamily != nil { themeManager.customFontFamily = nil }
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
                            .liquidGlassSurface(cornerRadius: 999, clear: true, live: false, interactive: false, solid: true, floating: false)
                    }
                }
                .overlay {
                    Capsule()
                        .strokeBorder(themeManager.hairline(0.08), lineWidth: 0.6)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: 20))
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
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: islandSettings.isEnabled)
    }

    private func islandToggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            SettingsSoftBadge(systemName: icon, tint: themeManager.accentForeground)

            Text(title)
                .font(.app(size: 15))
                .foregroundStyle(themeManager.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 8)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(SoundingToggleStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var appearanceThemeCard: some View {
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
            .padding(.bottom, 10)
        }
    }

    private var appearanceEffectsCard: some View {
        card {
            SettingsCornerScaleSection()

            rowDivider(inset: 16)

            SettingsGlassModeCard()

            rowDivider(inset: 16)

            SettingsHDRColorCard()
        }
    }

    private var presetDeckCard: some View {
        card {
            if presetDeckExpanded {
                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        Button {
                            SoundEffects.play(.fall)
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                presetDeckExpanded = false
                            }
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(themeManager.textSecondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(themeManager.textPrimary.opacity(0.08)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(SettingsRowPressStyle(cornerRadius: 16))
                        .padding(.trailing, 12)
                        .accessibilityLabel("preset_deck_collapse".localized)
                    }

                    presetDeck
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 10)
                }
                .transition(.opacity)
            } else {
                Button {
                    SoundEffects.play(.rise)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        presetDeckExpanded = true
                    }
                } label: {
                    HStack(spacing: 12) {
                        SettingsIconBadge(systemName: "square.stack.3d.up.fill", tint: themeManager.accentForeground)

                        activePresetSwatches

                        Spacer(minLength: 8)

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(themeManager.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SettingsRowPressStyle())
                .accessibilityLabel("preset_deck_expand".localized)
                .transition(.opacity)
            }
        }
    }

    private var activePresetSwatches: some View {
        let palette = themeManager.activePreset?.palette(isDark: themeManager.isDarkMode)
        let colors = [
            Color(hex: palette?.background ?? "#E4EEF5"),
            Color(hex: palette?.surface ?? "#FFFFFF"),
            Color(hex: palette?.fill ?? "#C9D6E3"),
            Color(hex: palette?.accent ?? "#007AFF")
        ]
        return HStack(spacing: -6) {
            ForEach(colors.indices, id: \.self) { index in
                Circle()
                    .fill(colors[index])
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(themeManager.hairline(0.22), lineWidth: 0.6))
            }
        }
    }

    private var deckPresets: [ColorPreset] {
        let presets = ColorPreset.all
        guard let index = presets.firstIndex(where: { $0.id == themeManager.activePresetID }) else {
            return presets
        }
        return Array(presets[index...] + presets[..<index])
    }

    private var presetDeck: some View {
        CardSwap(items: deckPresets, cardSize: CGSize(width: 190, height: 240), stepX: 30, stepY: 22) { preset, _ in
            deckCard(preset)
        } onSwap: { preset in
            SoundEffects.play(.tap)
            applyPresetFromDeck(preset)
        }
        .frame(maxWidth: .infinity)
    }

    private func applyPresetFromDeck(_ preset: ColorPreset) {
        themeManager.applyPreset(preset)
    }

    private func deckCard(_ preset: ColorPreset) -> some View {
        let backdrop = preset.backdrop(isDark: themeManager.isDarkMode)!
        let palette = preset.palette(isDark: themeManager.isDarkMode)
        let selected = themeManager.activePresetID == preset.id
        let lightText = backdropLuminance(backdrop.mid) <= 0.6
        let textColor = lightText ? Color.white : Color(hex: "#1F2126")
        return ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hex: backdrop.top), Color(hex: backdrop.mid), Color(hex: backdrop.bottom)],
                startPoint: .top,
                endPoint: .bottom
            )

            GeometryReader { proxy in
                ForEach(Array(backdrop.blobs.prefix(2).enumerated()), id: \.offset) { _, blob in
                    let diameter = proxy.size.width * blob.width * 2
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: blob.color).opacity(blob.opacity), Color(hex: blob.color).opacity(0)],
                                center: .center,
                                startRadius: 0,
                                endRadius: diameter / 2
                            )
                        )
                        .frame(width: diameter, height: diameter)
                        .position(x: proxy.size.width * blob.x, y: proxy.size.height * blob.y)
                }
            }

            deckMiniPreview(palette: palette, dark: themeManager.isDarkMode, textColor: textColor)
                .padding(12)

            if selected {
                HStack {
                    Spacer()
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(textColor)
                        .padding(10)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color(hex: backdrop.border).opacity(0.7), lineWidth: 1)
        )
    }

    private func deckMiniPreview(palette: ColorPreset.Palette, dark: Bool, textColor: Color) -> some View {
        let background = Color(hex: palette.background)
        let surface = Color(hex: palette.surface)
        let fill = Color(hex: palette.fill)
        let accent = Color(hex: palette.accent)
        let secondary = textColor.opacity(0.55)
        let tertiary = textColor.opacity(0.35)

        return VStack(alignment: .leading, spacing: 4) {
            skeletonBar(width: 30, height: 3, color: tertiary)
                .padding(.leading, 2)

            miniCard(surface: surface, dark: dark) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [accent, fill],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 15, height: 15)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))

                    VStack(alignment: .leading, spacing: 3) {
                        skeletonBar(width: 36, height: 4, color: textColor.opacity(0.7))
                        skeletonBar(width: 24, height: 3, color: secondary)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 5, weight: .bold))
                        .foregroundStyle(tertiary)
                }
            }

            skeletonBar(width: 34, height: 3, color: tertiary)
                .padding(.leading, 2)

            miniCard(surface: surface, dark: dark) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Circle().fill(accent.opacity(0.85)).frame(width: 7, height: 7)
                        skeletonBar(width: 30, height: 3.5, color: textColor.opacity(0.75))
                        Spacer(minLength: 0)
                        HStack(spacing: -2) {
                            ForEach(0..<4, id: \.self) { index in
                                Circle()
                                    .fill(swatchColor(index, background: background, surface: surface, fill: fill, accent: accent))
                                    .frame(width: 6, height: 6)
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 0.4))
                            }
                        }
                    }

                    HStack(spacing: 2) {
                        miniSegment(selected: false, accent: accent, textColor: textColor, dark: dark)
                        miniSegment(selected: true, accent: accent, textColor: textColor, dark: dark)
                    }
                }
            }

            miniCard(surface: surface, dark: dark) {
                VStack(spacing: 4) {
                    miniColorRow(swatch: accent, textColor: textColor)
                    miniColorRow(swatch: background, textColor: textColor)
                }
            }

            miniCard(surface: surface, dark: dark) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 5, weight: .semibold))
                            .foregroundStyle(accent)
                        skeletonBar(width: 44, height: 3.5, color: textColor.opacity(0.75))
                        Spacer(minLength: 0)
                        skeletonBar(width: 14, height: 3, color: secondary)
                    }

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.black.opacity(dark ? 0.22 : 0.08))
                            .frame(height: 3)
                        Capsule()
                            .fill(accent.opacity(0.85))
                            .frame(width: 44, height: 3)
                        Circle()
                            .fill(Color.white.opacity(0.95))
                            .frame(width: 7, height: 7)
                            .offset(x: 40)
                    }
                }
            }
        }
    }

    private func skeletonBar(width: CGFloat, height: CGFloat, color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: height)
    }

    private func miniCard<Content: View>(surface: Color, dark: Bool, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(surface.opacity(dark ? 0.42 : 0.74))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(dark ? 0.15 : 0.5), lineWidth: 0.6)
            )
    }

    private func miniSegment(selected: Bool, accent: Color, textColor: Color, dark: Bool) -> some View {
        Capsule()
            .fill(selected ? Color.white.opacity(0.85) : textColor.opacity(0.5))
            .frame(width: 26, height: 3)
            .frame(maxWidth: .infinity)
            .frame(height: 13)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(selected ? accent.opacity(0.9) : Color.black.opacity(dark ? 0.2 : 0.06))
            )
    }

    private func miniColorRow(swatch: Color, textColor: Color) -> some View {
        HStack(spacing: 4) {
            skeletonBar(width: 40, height: 3, color: textColor.opacity(0.65))
            Spacer(minLength: 0)
            Capsule()
                .fill(textColor.opacity(0.16))
                .frame(width: 16, height: 6)
            Circle()
                .fill(swatch)
                .frame(width: 8, height: 8)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 0.5))
        }
    }

    private func swatchColor(_ index: Int, background: Color, surface: Color, fill: Color, accent: Color) -> Color {
        switch index {
        case 0: return background
        case 1: return surface
        case 2: return fill
        default: return accent
        }
    }

    private func backdropLuminance(_ hex: String) -> Double {
        let value = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard value.count == 6, let number = UInt64(value, radix: 16) else { return 0 }
        let red = Double((number >> 16) & 0xFF) / 255
        let green = Double((number >> 8) & 0xFF) / 255
        let blue = Double(number & 0xFF) / 255
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    private var themeSegmentedControl: some View {
        HStack(spacing: 8) {
            ForEach(AppTheme.allCases, id: \.self) { theme in
                let isSelected = themeManager.selectedTheme == theme

                Button {
                    guard !isSelected else { return }
                    SoundEffects.play(.sparkle)
                    InteractionTiming.perform {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            themeManager.selectedTheme = theme
                        }
                    }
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
                    .frame(height: 40)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                isSelected
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: [
                                                themeManager.accentColor.opacity(0.86).hdrAccent,
                                                themeManager.accentColor.hdrAccent
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    : AnyShapeStyle(themeManager.surfacePrimary.opacity(themeManager.isDarkMode ? 0.42 : 0.56))
                            )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                isSelected ? themeManager.accentColor.opacity(0.55) : themeManager.borderSecondary.opacity(0.5),
                                lineWidth: isSelected ? 0.9 : 0.6
                            )
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleButtonStyle(scale: 0.95))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
    private func themeSymbol(_ theme: AppTheme) -> String {
        switch theme {
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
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
                        withAnimation(.easeInOut(duration: 0.15)) {
                            themeManager.resetAllColors()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 9, weight: .bold))
                            Text("reset".localized)
                                .font(.app(size: 11, weight: .medium))
                        }
                        .foregroundStyle(themeManager.statusDanger)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(themeManager.statusDanger.opacity(0.12)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
                    .accessibilityLabel("reset".localized + " " + "color".localized)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            rowDivider(inset: 16)

            ForEach(Array(ThemeColorSlot.allCases.enumerated()), id: \.element) { index, slot in
                colorRow(slot)

                if index < ThemeColorSlot.allCases.count - 1 {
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
                withAnimation(.easeInOut(duration: 0.15)) {
                    themeManager.resetColor(slot)
                }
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
                    withAnimation(.spring(response: 0.19, dampingFraction: 0.7)) {
                        tabBarStyleManager.resetFloatingConfig()
                    }
                    SoundEffects.play(.tap)
                }) {
                    Text("reset".localized)
                        .font(.app(size: 14, weight: .medium))
                        .foregroundColor(themeManager.accentForeground)
                        .opacity(tabBarStyleManager.floatingConfig == .default ? 0.4 : 1)
                }
                .disabled(tabBarStyleManager.floatingConfig == .default)
                .accessibilityLabel("reset".localized + " " + "floating_tabbar_customize".localized)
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

                Text(String(format: "%.0f %@", locale: LanguageManager.shared.locale, arguments: [value.wrappedValue, unit]))
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundColor(themeManager.accentForeground)
            }

            Slider(value: value, in: minValue...maxValue, step: 1)
                .tint(themeManager.accentColor)
        }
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
                        SoundEffects.play(.sparkle)
                        Haptics.success()
                    } else {
                        SoundEffects.play(.error)
                        Haptics.error()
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
        .accessibilityLabel(icon.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isPending ? "loading".localized : "")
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
            .background {
                RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                    .fill(tint.opacity(0.18))
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                    .strokeBorder(.white.opacity(0.20), lineWidth: 0.6)
            }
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
            .background {
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .fill(tint.opacity(0.15))
            }
    }
}

private struct SoundPreviewButton: View {
    @Environment(ThemeManager.self) private var themeManager
    let sample: SoundSample
    var body: some View {
        Button {
            SoundEffects.play(sample.sound)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: sample.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                    .frame(width: 32, height: 32)
                    .background(
                        Circle().fill(themeManager.accentColor.opacity(0.16))
                    )

                Text(sample.titleKey.localized)
                    .font(.app(size: 10, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                themeManager.surfacePrimary.opacity(themeManager.isDarkMode ? 0.32 : 0.46),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(themeManager.borderSecondary.opacity(0.45), lineWidth: 0.6)
            }
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: 16, scales: true))
        .accessibilityLabel(sample.titleKey.localized)
    }
}

struct SettingsRowPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var cornerRadius: CGFloat = 16
    var highlight: Color = Color.primary.opacity(0.05)
    var sound: UISound? = nil
    var scales: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(pressed ? highlight : Color.clear)
                    .padding(.horizontal, scales ? 0 : 4)
                    .padding(.vertical, scales ? 0 : 2)
            }
            .scaleEffect(scales && pressed && !reduceMotion ? 0.97 : 1)
            .opacity(pressed ? 0.94 : 1)
            .animation(
                reduceMotion ? nil : (pressed ? AppMotion.Mass.small.press : AppMotion.Mass.small.release),
                value: pressed
            )
            .onChange(of: configuration.isPressed) { _, isPressed in
                guard isPressed else { return }
                Haptics.light()
                if let sound {
                    SoundEffects.play(sound)
                }
            }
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

    private func tabBarStyleItem(style: TabBarStyle) -> some View {
        Button(action: {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                tabBarStyleManager.currentStyle = style
            }
            Haptics.selection()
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
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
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
                VStack(spacing: 10) {
                    appearanceThemeCard
                    presetDeckCard
                    colorSlotCard
                    appearanceEffectsCard
                }
            }
        case .general:
            settingsSection("general") {
                card {
                    fontInlineSection
                    rowDivider(inset: 16)
                    languageRow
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
        case .tabOrder:
            settingsSection("tab_order_title") {
                card {
                    TabOrderInlineView()
                        .environment(themeManager)
                }
            }
        case .sound:
            settingsSection("section_sound") {
                SettingsSoundCard()
            }
        case .island:
            settingsSection("live_island") {
                card {
                    islandSettingsContent
                }
            }
        case .download:
            settingsSection("download") {
                VStack(spacing: 10) {
                    SettingsConnectionsCard()
                    card {
                        deviceIdentityRow
                    }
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
                    Text("device_serial_row_title".localized)
                        .font(.app(size: 16))
                        .foregroundStyle(themeManager.textPrimary)
                    Text("device_serial_row_subtitle".localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Text(resolvedSerial ?? "device_serial_not_set".localized)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(resolvedSerial == nil ? themeManager.statusDanger : themeManager.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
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
        .liquidGlassSurface(cornerRadius: AppCorner.r(20), clear: true, live: false, interactive: false, solid: true, showsRim: !themeManager.isDarkMode)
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

private struct ThrottledSlider<Value: BinaryFloatingPoint>: View {
    @Binding var value: Value
    let range: ClosedRange<Value>
    let step: Value
    var commitInterval: TimeInterval = 0.18
    var commitOnEndOnly: Bool = false
    var onDraftChange: ((Value) -> Void)? = nil
    var onEditingChanged: ((Bool) -> Void)? = nil
    var tint: Color = .accentColor
    var label: String = ""
    var valueText: (Value) -> String = { "\(Double($0))" }
    var hapticOnStep: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var draft: Value?
    @State private var isScrubbing = false
    @State private var throttle = SliderCommitThrottle()

    private let thumbSize: CGFloat = 22
    private let trackHeight: CGFloat = 6
    private let hitHeight: CGFloat = 30

    private var current: Value { draft ?? value }

    private var progress: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let p = (current - range.lowerBound) / span
        return CGFloat(min(max(p, 0), 1))
    }

    private func snap(_ raw: Value) -> Value {
        guard step > 0 else { return raw }
        let offset = raw - range.lowerBound
        let steps = (offset / step).rounded()
        return min(max(range.lowerBound + steps * step, range.lowerBound), range.upperBound)
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let travel = max(width - thumbSize, 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.10))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(tint)
                    .frame(width: max(trackHeight, trackHeight + travel * progress), height: trackHeight)
                Circle()
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .glassRecipeEffect(.thumb, cornerRadius: thumbSize / 2)
                    .scaleEffect(isScrubbing ? 1.14 : 1)
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.72),
                        value: isScrubbing
                    )
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.28), radius: 4, x: 0, y: 2)
                    .offset(x: travel * progress)
            }
            .frame(height: hitHeight)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isScrubbing {
                            isScrubbing = true
                            onEditingChanged?(true)
                        }
                        let p = min(max((gesture.location.x - thumbSize / 2) / travel, 0), 1)
                        let raw = range.lowerBound + Value(p) * (range.upperBound - range.lowerBound)
                        let snapped = snap(raw)
                        if hapticOnStep, snapped != draft {
                            Haptics.selection()
                        }
                        draft = snapped
                        onDraftChange?(snapped)
                        if !commitOnEndOnly {
                            throttle.schedule(commit: { value = snapped }, interval: commitInterval)
                        }
                    }
                    .onEnded { _ in
                        throttle.cancelPending()
                        if let draft { value = draft }
                        isScrubbing = false
                        self.draft = nil
                        onEditingChanged?(false)
                    }
            )
        }
        .frame(height: hitHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText(value))
        .accessibilityAdjustableAction { direction in
            let stepped: Value
            switch direction {
            case .increment: stepped = snap(value) + step
            case .decrement: stepped = snap(value) - step
            @unknown default: return
            }
            let next = min(max(stepped, range.lowerBound), range.upperBound)
            guard next != value else { return }
            value = next
            Haptics.selection()
        }
    }
}

private final class SliderCommitThrottle {
    var lastCommitAt: TimeInterval = 0
    var pending: DispatchWorkItem?

    func cancelPending() {
        pending?.cancel()
        pending = nil
    }

    func schedule(commit: @escaping () -> Void, interval: TimeInterval) {
        let now = Date().timeIntervalSinceReferenceDate
        let elapsed = now - lastCommitAt
        if elapsed >= interval {
            cancelPending()
            commit()
        } else if pending == nil {
            let item = DispatchWorkItem {
                self.lastCommitAt = Date().timeIntervalSinceReferenceDate
                commit()
            }
            pending = item
            DispatchQueue.main.asyncAfter(deadline: .now() + (interval - elapsed), execute: item)
        }
    }
}

struct SettingsSoundCard: View {
    @Environment(ThemeManager.self) private var themeManager
    @AppStorage(SoundEffects.enabledKey) private var soundEffects = true
    @AppStorage(SoundEffects.volumeKey) private var soundVolume = 1.0
    @AppStorage(SoundEffects.modeKey) private var soundModeRaw = SoundMode.standard.rawValue
    @Namespace private var soundModeNS

    private var currentSoundMode: SoundMode {
        SoundMode(rawValue: soundModeRaw) ?? .standard
    }

    private var soundVolumeSymbol: String {
        if soundVolume <= 0.001 { return "speaker.slash.fill" }
        if soundVolume < 0.34 { return "speaker.wave.1.fill" }
        if soundVolume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        VStack(spacing: 0) {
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
                        Image(systemName: soundVolumeSymbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(themeManager.accentColor)
                            .frame(width: 18)

                        Slider(value: $soundVolume, in: 0...1, onEditingChanged: { editing in
                            if !editing { SoundEffects.play(.tap) }
                        })
                            .tint(themeManager.accentColor)
                            .onChange(of: soundVolume) { _, newValue in
                                SoundEffects.setVolume(newValue)
                            }

                        Text("\(Int((soundVolume * 100).rounded()))%")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(themeManager.textSecondary)
                            .frame(width: 38, alignment: .trailing)
                    }

                    HStack {
                        Text("sound_mode".localized)
                            .font(.app(size: 12, weight: .medium))
                            .foregroundStyle(themeManager.textSecondary)

                        Spacer()

                        Text(currentSoundMode.titleKey.localized)
                            .font(.app(size: 11, weight: .semibold))
                            .foregroundStyle(themeManager.accentForeground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(themeManager.accentColor.opacity(0.16)))
                    }

                    HStack(spacing: 8) {
                        ForEach(SoundMode.allCases) { mode in
                            modeChip(mode)
                        }
                    }

                    Text(currentSoundMode.subtitleKey.localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .animation(.easeInOut(duration: 0.15), value: soundModeRaw)

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                        spacing: 8
                    ) {
                        ForEach(SoundSample.allCases) { sample in
                            SoundPreviewButton(sample: sample)
                                .environment(themeManager)
                        }
                    }
                }
                .disabled(!soundEffects)
                .opacity(soundEffects ? 1 : 0.45)
                .animation(.easeInOut(duration: 0.15), value: soundEffects)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
        .liquidGlassSurface(cornerRadius: AppCorner.r(20), clear: true, live: false, interactive: false, solid: true, showsRim: !themeManager.isDarkMode)
        .fluentCardOutline(cornerRadius: AppCorner.r(20), accent: themeManager.accentColor)
    }

    private func modeChip(_ mode: SoundMode) -> some View {
        let isSelected = currentSoundMode == mode

        return Button {
            SoundEffects.setMode(mode)
            SoundEffects.play(.tap)
            InteractionTiming.perform {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.76)) {
                    soundModeRaw = mode.rawValue
                }
            }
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
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [themeManager.accentColor, themeManager.accentColor.opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .matchedGeometryEffect(id: "soundMode.selected", in: soundModeNS)
                } else {
                    Capsule().fill(Color.clear)
                        .cachedGlassHighlight(cornerRadius: 20)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(themeManager.hairline(0.08), lineWidth: 0.6)
            }
            .scaleEffect(isSelected ? 1 : 0.97)
            .animation(.spring(response: 0.2, dampingFraction: 0.74), value: isSelected)
            .contentShape(Capsule())
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: 16))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SettingsConnectionsCard: View {
    @Environment(ThemeManager.self) private var themeManager
    @AppStorage(DownloadConnectionSettings.key) private var downloadConnections = DownloadConnectionSettings.fallback

    var body: some View {
        VStack(spacing: 0) {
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
        .liquidGlassSurface(cornerRadius: AppCorner.r(20), clear: true, live: false, interactive: false, solid: true, showsRim: !themeManager.isDarkMode)
        .fluentCardOutline(cornerRadius: AppCorner.r(20), accent: themeManager.accentColor)
    }
}

struct SettingsGlassModeCard: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var draft: Double = 0
    @State private var isScrubbing = false

    private var shown: Double { isScrubbing ? draft : themeManager.glassIntensity }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SettingsSoftBadge(systemName: "sparkles", tint: themeManager.accentForeground)

                Text("glass_mode".localized)
                    .font(.app(size: 15))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer(minLength: 8)

                Text("\(Int((shown * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(themeManager.accentForeground)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(themeManager.accentColor.opacity(0.12)))
                    .monospacedDigit()
            }

            ThrottledSlider(
                value: Binding(
                    get: { themeManager.glassIntensity },
                    set: { apply($0) }
                ),
                range: 0...1,
                step: 0.01,
                commitOnEndOnly: true,
                onDraftChange: { draft = $0 },
                onEditingChanged: { isScrubbing = $0 },
                tint: themeManager.accentColor,
                label: "glass_mode".localized,
                valueText: { "\(Int(($0 * 100).rounded()))%" }
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func apply(_ value: Double) {
        draft = value
        themeManager.glassIntensity = value
        themeManager.syncGlassEnabledToIntensity()
    }
}

struct SettingsHDRColorCard: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var draft: Double = 0.8
    @State private var isScrubbing = false

    private var shown: Double {
        min(max(isScrubbing ? draft : themeManager.hdrStrength, 0), 1.6)
    }

    private var usable: Bool { HDRSupport.isAvailable }

    private var hintKey: String {
        if !HDRSupport.isAPIAvailable { return "hdr_color_requires_ios26" }
        if !HDRSupport.isDisplayCapable { return "hdr_color_unavailable" }
        return "hdr_color_hint"
    }

    private static func multiplierText(_ value: Double) -> String {
        String(format: "%.1f×", locale: LanguageManager.shared.locale, arguments: [1 + value])
    }

    var body: some View {
        @Bindable var tm = themeManager
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                SettingsSoftBadge(systemName: "sun.max.fill", tint: themeManager.accentForeground)

                Text("hdr_color".localized)
                    .font(.app(size: 15))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer()

                Toggle("", isOn: $tm.hdrColorEnabled)
                    .labelsHidden()
                    .toggleStyle(SoundingToggleStyle())
                    .disabled(!usable)
            }

            Text(hintKey.localized)
                .font(.app(size: 11))
                .foregroundColor(usable ? themeManager.textSecondary : themeManager.statusWarning)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 38)

            if usable && themeManager.hdrColorEnabled {
                HStack(spacing: 10) {
                    Text("1.0×")
                        .font(.app(size: 11))
                        .foregroundColor(themeManager.textTertiary)

                    ThrottledSlider(
                        value: Binding(
                            get: { themeManager.hdrStrength },
                            set: { apply($0) }
                        ),
                        range: 0...1.6,
                        step: 0.1,
                        commitOnEndOnly: true,
                        onDraftChange: { draft = $0 },
                        onEditingChanged: { isScrubbing = $0 },
                        tint: themeManager.accentColor,
                        label: "hdr_color".localized,
                        valueText: { Self.multiplierText($0) },
                        hapticOnStep: true
                    )

                    Text(Self.multiplierText(shown))
                        .font(.app(size: 11, weight: .medium))
                        .foregroundColor(themeManager.textSecondary)
                        .frame(width: 40, alignment: .trailing)
                        .monospacedDigit()
                }
                .padding(.leading, 38)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func apply(_ value: Double) {
        draft = value
        themeManager.hdrStrength = value
    }
}

struct SettingsCornerScaleSection: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var draft: CGFloat = 1
    @State private var isScrubbing = false

    private var shown: CGFloat { isScrubbing ? draft : themeManager.cornerScale }

    private var previewRadius: CGFloat {
        min(11, max(2, 2 + shown * 6))
    }

    private static func scaleText(_ value: CGFloat) -> String {
        String(format: "×%.2f", locale: LanguageManager.shared.locale, arguments: [value])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("corner_style".localized)
                    .font(.app(size: 15))
                    .foregroundStyle(themeManager.textPrimary)

                Spacer(minLength: 8)

                Text(Self.scaleText(shown))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(themeManager.accentForeground)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(themeManager.accentColor.opacity(0.12)))
                    .monospacedDigit()
            }

            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: previewRadius, style: .continuous)
                    .fill(themeManager.accentColor.opacity(0.16))
                    .overlay {
                        RoundedRectangle(cornerRadius: previewRadius, style: .continuous)
                            .strokeBorder(themeManager.accentColor.opacity(0.5), lineWidth: 1)
                    }
                    .frame(width: 26, height: 26)

                ThrottledSlider(
                    value: Binding(
                        get: { themeManager.cornerScale },
                        set: { apply($0) }
                    ),
                    range: AppCorner.minScale...AppCorner.maxScale,
                    step: 0.05,
                    commitOnEndOnly: true,
                    onDraftChange: { draft = $0 },
                    onEditingChanged: { isScrubbing = $0 },
                    tint: themeManager.accentColor,
                    label: "corner_style".localized,
                    valueText: { Self.scaleText($0) },
                    hapticOnStep: true
                )

                Image(systemName: "app")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(themeManager.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func apply(_ value: CGFloat) {
        draft = value
        themeManager.cornerScale = value
    }
}
