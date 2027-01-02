import SwiftUI
import Foundation

struct TestFlightDownloadView: View {
    var showsCloseButton: Bool = true
    var showsNavigationStack: Bool = true

    @StateObject private var manager = TestFlightDownloadManager.shared
    @State private var scrollTracker = ScrollVelocityTracker()
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themeManager

    @State private var appleID = ""
    @State private var applePassword = ""
    @State private var code = ""
    @State private var showPassword = false
    @State private var focusTag: Int? = 0
    @State private var buildsApp: TestFlightApp?
    @State private var switchToDownloadsAfterSheet = false
    @State private var metadata: [String: iTunesSearchResult] = [:]
    @State private var metadataLoading: Set<String> = []
    @State private var metadataCache: [String: TFMetadataCache.Entry] = [:]
    @State private var showAccounts = false
    @State private var showRegions = false
    @State private var showTFAppsWeb = ProcessInfo.processInfo.arguments.contains("-showTFApps")
    @State private var searchText = ""

    var body: some View {
        Group {
            if showsNavigationStack {
                NavigationStack { content }
            } else {
                content
            }
        }
        .overlay(alignment: .bottomTrailing) {
            tfAppsFloatingButton
        }
        .fullScreenCover(isPresented: $showTFAppsWeb) {
            TFAppsWebSheet()
                .environment(themeManager)
        }
    }

    private var tfAppsFloatingButton: some View {
        Button {
            SoundEffects.play(.tap)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                showTFAppsWeb = true
            }
        } label: {
            Image("TestFlightIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .shadow(color: Color.black.opacity(0.28), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 18)
        .padding(.bottom, 88)
    }

    @ViewBuilder
    private var content: some View {
        if manager.imported {
            appList
        } else if manager.isRestoringSession {
            restoringPage
        } else {
            loginPage
        }
    }

    private var restoringPage: some View {
        ZStack {
            LiquidGlassBackdrop()
                .environment(themeManager)
            VStack(spacing: 10) {
                ProgressView()
                Text("loading".localized)
                    .font(.app(size: 12, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
            }
        }
        .navigationTitle("TestFlight")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var loginPage: some View {
        ZStack(alignment: .topLeading) {
            LiquidGlassBackdrop()
                .environment(themeManager)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 8)

                    VStack(spacing: 16) {
                        Image("AppLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 100, height: 100)
                            .cornerRadius(12)
                            .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 5)

                        Text("TestFlight")
                            .font(.app(size: 34, weight: .bold))
                            .foregroundStyle(themeManager.textPrimary)
                    }
                    .padding(.top, 24)
                    .padding(.bottom, 32)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("testflight_email".localized)
                            .font(.app(.headline))
                            .foregroundColor(themeManager.textPrimary)
                        AppleLoginTextField(
                            text: $appleID,
                            placeholder: NSLocalizedString("enter_apple_id", comment: ""),
                            tag: 0,
                            keyboardType: .emailAddress,
                            returnKeyType: .next,
                            isSecure: false,
                            contentType: .username,
                            accent: themeManager.accentColor,
                            focusTag: $focusTag,
                            onCommit: { focusTag = 1 }
                        )
                        .frame(height: 52)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("testflight_password".localized)
                            .font(.app(.headline))
                            .foregroundColor(themeManager.textPrimary)
                        ZStack(alignment: .trailing) {
                            AppleLoginTextField(
                                text: $applePassword,
                                placeholder: NSLocalizedString("enter_password", comment: ""),
                                tag: 1,
                                keyboardType: .default,
                                returnKeyType: manager.requiresCode ? .next : .go,
                                isSecure: !showPassword,
                                contentType: .password,
                                accent: themeManager.accentColor,
                                focusTag: $focusTag,
                                onCommit: {
                                    if manager.requiresCode {
                                        focusTag = 2
                                    } else {
                                        focusTag = nil
                                        submitLogin()
                                    }
                                }
                            )
                            .frame(height: 52)
                            .padding(.trailing, 44)

                            Button(action: { showPassword.toggle() }) {
                                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundColor(themeManager.textSecondary)
                                    .frame(width: 44, height: 52)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 2)
                            .accessibilityLabel(showPassword ? "hide_password".localized : "show_password".localized)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, manager.requiresCode ? 24 : 32)

                    if manager.requiresCode {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("two_factor_code".localized)
                                .font(.app(.headline))
                                .foregroundColor(themeManager.textPrimary)
                            AppleLoginTextField(
                                text: $code,
                                placeholder: NSLocalizedString("enter_6digit_code", comment: ""),
                                tag: 2,
                                keyboardType: .numberPad,
                                returnKeyType: .go,
                                isSecure: false,
                                contentType: .oneTimeCode,
                                accent: themeManager.accentColor,
                                focusTag: $focusTag,
                                maxLength: 6,
                                filterDigitsOnly: true,
                                onCommit: submitCode,
                                onTextChange: { value in
                                    if value.count == 6 { submitCode() }
                                }
                            )
                            .frame(height: 52)
                            Text("check_trusted_device".localized)
                                .font(.app(.caption))
                                .foregroundColor(themeManager.textSecondary)
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 32)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Button(action: submitLogin) {
                        HStack(spacing: 12) {
                            if manager.isLoggingIn {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    .scaleEffect(0.8)
                            }
                            Text(manager.isLoggingIn ? "testflight_logging_in".localized : "testflight_login".localized)
                                .font(.app(size: 17, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            LinearGradient(
                                colors: [themeManager.accentColor, themeManager.accentColor.opacity(0.8)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(16)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
                    .disabled(manager.isLoggingIn || appleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || applePassword.isEmpty)

                    if !manager.isLoggingIn,
                       let error = manager.error,
                       !error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(error)
                            .font(.app(size: 11))
                            .foregroundStyle(ThemeManager.shared.statusDanger)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 20)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if !showsNavigationStack {
                    GlassNavigationHeader(
                        title: "",
                        onLeading: {
                            Task {
                                let restored = await manager.cancelAddAccount()
                                if !restored {
                                    TabRouter.shared.select(.downloads)
                                }
                            }
                        }
                    )
                    .glassTopBackground()
                }
            }

            if showsNavigationStack {
                Button {
                    Task {
                        let restored = await manager.cancelAddAccount()
                        if !restored {
                            TabRouter.shared.select(.downloads)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                        Text("back".localized)
                            .font(.app(size: 14, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 4)
                .padding(.top, 8)
                .zIndex(1)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("back".localized) { dismiss() }
                        .foregroundColor(themeManager.textPrimary)
                }
            }
        }
        .onChange(of: manager.requiresCode) { _, required in
            if required {
                code = ""
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focusTag = 2 }
            }
        }
        .onAppear {
            prefillFromSettings()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { focusTag = 0 }
        }
        .alert("testflight_error".localized, isPresented: Binding(
            get: { manager.showsErrorAlert && manager.error != nil },
            set: { if !$0 { manager.error = nil; manager.showsErrorAlert = false } }
        )) {
            Button("ok".localized, role: .cancel) { manager.error = nil; manager.showsErrorAlert = false }
        } message: {
            Text(manager.error?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                 ? (manager.error ?? "")
                 : "testflight_login_failed".localized)
        }
    }

    private var appList: some View {
        ZStack {
            LiquidGlassBackdrop()
                .environment(themeManager)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    catalogHeader

                    if manager.apps.isEmpty {
                        emptyCatalog
                    } else if filteredApps.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 34, weight: .light))
                                .foregroundStyle(themeManager.textSecondary)
                            Text("no_results".localized)
                                .font(.app(size: 13))
                                .foregroundStyle(themeManager.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                    } else {
                        ForEach(filteredApps) { app in
                            AppSearchResultCardView(
                                app: displayResult(for: app),
                                onTap: { buildsApp = app },
                                onGetAction: { buildsApp = app },
                                isDownloading: manager.downloadingBundle == app.bundle,
                                iconURLOverride: TFIcon.resolvedURL(storedURL: app.iconURL, appID: app.appID)?.absoluteString,
                                previewFallbackIconURL: TFIcon.resolvedURL(storedURL: app.iconURL, appID: app.appID)?.absoluteString,
                                wholeCardTappable: false
                            )
                            .environment(themeManager)
                            .overlay(alignment: .bottom) {
                                Divider().overlay(themeManager.borderSecondary)
                                    .padding(.leading, 108)
                                    .padding(.trailing, 16)
                            }
                            .onAppear {
                                Task { await manager.loadIcon(for: app) }
                                Task { await loadMetadata(for: app) }
                            }
                        }
                    }

                    catalogActions
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .modifier(ScrollOffsetObserver(tracker: scrollTracker))
            .modifier(FastScrollEnvironment(tracker: scrollTracker))
            .refreshable {
                await manager.refreshCatalog()
                SoundEffects.play(.refresh)
            }
            .onChange(of: manager.apps.count, initial: true) { _, _ in
                Task { await prefetchMetadata() }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if !showsNavigationStack {
                        GlassNavigationHeader(title: "")
                    }
                    tfSearchBar
                }
                .glassTopBackground()
            }
        }
        .navigationTitle("TestFlight")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(showsNavigationStack ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("back".localized) { dismiss() }
                }
            }
        }
        .sheet(item: $buildsApp, onDismiss: {
            guard switchToDownloadsAfterSheet else { return }
            switchToDownloadsAfterSheet = false
            TabRouter.shared.select(.downloads)
        }) { app in
            TestFlightBuildsSheet(app: app, manager: manager, onDownloadStarted: {
                switchToDownloadsAfterSheet = true
                buildsApp = nil
            })
            .environment(themeManager)
        }
        .sheet(isPresented: $showAccounts) {
            TestFlightAccountsSheet(manager: manager)
                .environment(themeManager)
        }
        .sheet(isPresented: $showRegions) {
            TestFlightRegionSheet(manager: manager)
                .environment(themeManager)
        }
        .task {
            await restoreCachedMetadataAsync()
            await manager.revalidateCatalog()
        }
    }

    private var tfSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(themeManager.textSecondary)
            TextField("search".localized, text: $searchText)
                .font(.app(size: 14))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(themeManager.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(12), style: .continuous)
                .fill(themeManager.surfacePrimary.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(12), style: .continuous)
                .strokeBorder(themeManager.borderSecondary, lineWidth: 0.5)
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var filteredApps: [TestFlightApp] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !keyword.isEmpty else { return manager.apps }
        return manager.apps.filter { app in
            let haystack = [
                app.name,
                app.bundle,
                app.appID ?? "",
                app.developerName ?? "",
                app.version ?? ""
            ].joined(separator: " ").lowercased()
            return haystack.contains(keyword)
        }
    }

    private var catalogHeader: some View {
        HStack(spacing: 8) {
            Button {
                showAccounts = true
            } label: {
                HStack(spacing: 4) {
                    Text(manager.accountEmail ?? "TestFlight")
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                }
            }
            .buttonStyle(.plain)
            Button {
                showRegions = true
            } label: {
                HStack(spacing: 4) {
                    if manager.preferredRegion.isEmpty {
                        Image(systemName: "globe")
                            .font(.system(size: 10, weight: .semibold))
                        Text("testflight_region_auto".localized)
                            .font(.app(size: 11, weight: .semibold))
                            .lineLimit(1)
                    } else {
                        Text(CountryHelpers.flag(country: manager.preferredRegion))
                            .font(.app(size: 11))
                        Text(RegionNames.localizedName(for: manager.preferredRegion))
                            .font(.app(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(themeManager.capsuleForeground)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .liquidGlassActionCapsule()
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            Text(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                 ? String(format: "testflight_catalog_count".localized, manager.apps.count)
                 : "\(filteredApps.count)/\(manager.apps.count)")
                .font(.app(size: 11, weight: .medium))
                .foregroundStyle(themeManager.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var emptyCatalog: some View {
        VStack(spacing: 10) {
            Image(systemName: "paperplane")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(themeManager.textSecondary)
            Text("testflight_no_apps".localized)
                .font(.app(size: 13))
                .foregroundStyle(themeManager.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private var catalogActions: some View {
        Group {
            if let url = manager.lastOutput {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ThemeManager.shared.statusSuccess)
                    Text(url.lastPathComponent)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 6)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                        .fill(themeManager.backgroundSecondary)
                )
                .padding(.horizontal, 16)
                .padding(.top, 20)
            }
        }
    }

    private func displayResult(for app: TestFlightApp) -> iTunesSearchResult {
        metadata[app.id] ?? fallbackResult(for: app)
    }

    private func fallbackResult(for app: TestFlightApp) -> iTunesSearchResult {
        let seedSource = app.appID ?? app.name
        let seed = seedSource.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        let trackID = Int(app.appID ?? "") ?? seed
        return iTunesSearchResult(
            trackId: trackID,
            trackName: app.name,
            artistName: nil,
            bundleId: app.bundle,
            version: app.version ?? "",
            formattedPrice: nil,
            price: nil,
            currency: nil,
            trackViewUrl: "",
            artworkUrl60: nil,
            artworkUrl100: app.iconURL?.absoluteString,
            artworkUrl512: nil,
            screenshotUrls: nil,
            ipadScreenshotUrls: nil,
            description: nil,
            releaseNotes: nil,
            sellerName: nil,
            genres: nil,
            primaryGenreName: nil,
            contentAdvisoryRating: nil,
            averageUserRating: nil,
            userRatingCount: nil,
            fileSizeBytes: nil,
            minimumOsVersion: nil,
            currentVersionReleaseDate: nil,
            releaseDate: nil,
            isGameCenterEnabled: nil,
            supportedDevices: nil,
            languageCodesISO2A: nil,
            advisories: nil,
            features: nil
        )
    }

    @MainActor
    private func prefetchMetadata() async {
        let apps = manager.apps
        guard !apps.isEmpty else { return }
        let maxConcurrent = 8
        await withTaskGroup(of: Void.self) { group in
            var index = 0
            let initial = min(maxConcurrent, apps.count)
            while index < initial {
                let app = apps[index]
                group.addTask { @MainActor in await self.loadMetadata(for: app) }
                index += 1
            }
            while await group.next() != nil {
                if index < apps.count {
                    let app = apps[index]
                    group.addTask { @MainActor in await self.loadMetadata(for: app) }
                    index += 1
                }
            }
        }
    }

    @MainActor
    private func loadMetadata(for app: TestFlightApp) async {
        if let cached = metadataCache[app.id] {
            if metadata[app.id] == nil { metadata[app.id] = cached.result }
            if TFMetadataCache.isFresh(cached) { return }
        } else if metadata[app.id] != nil {
            return
        }
        guard !metadataLoading.contains(app.id) else { return }
        metadataLoading.insert(app.id)
        defer { metadataLoading.remove(app.id) }
        let preferred = manager.metadataRegion
        var regions = [preferred]
        if preferred.lowercased() != "us" { regions.append("us") }

        var result: iTunesSearchResult?
        var lastError = ""
        for region in regions {
            async let byBundle: (iTunesSearchResult?, String) = {
                guard !app.bundle.isEmpty else { return (nil, "no bundle") }
                do { return (try await iTunesClient.shared.lookup(bundleIdentifier: app.bundle, countryCode: region), "") }
                catch { return (nil, error.localizedDescription) }
            }()
            async let byTrack: (iTunesSearchResult?, String) = {
                guard let trackID = Int(app.appID ?? "") else { return (nil, "no trackID") }
                do { return (try await iTunesClient.shared.lookup(trackId: trackID, countryCode: region), "") }
                catch { return (nil, error.localizedDescription) }
            }()
            let pair = await (byBundle, byTrack)
            if let value = pair.0.0 ?? pair.1.0 {
                result = value
                break
            }
            let errors = [pair.0.1, pair.1.1].filter { !$0.isEmpty }
            lastError = errors.isEmpty ? "no result" : errors.joined(separator: " | ")
        }
        DiagnosticsLog.log("tf meta \(app.bundle) id=\(app.appID ?? "-") region=\(preferred) shots=\(result?.screenshotUrls?.count ?? -1) err=\(lastError)")

        let hasScreenshots = !(result?.screenshotUrls?.isEmpty ?? true)
            || !(result?.ipadScreenshotUrls?.isEmpty ?? true)
        if (result == nil || !hasScreenshots), !app.name.isEmpty {
            let hits = (try? await iTunesClient.shared.search(
                term: app.name,
                limit: 10,
                countryCode: preferred
            )) ?? nil
            if let hits, !hits.isEmpty {
                result = hits.first { $0.bundleId == app.bundle }
                    ?? hits.first { $0.trackName.localizedCaseInsensitiveCompare(app.name) == .orderedSame }
                    ?? hits.first
            }
        }

        if let result {
            metadata[app.id] = result
            metadataCache[app.id] = TFMetadataCache.Entry(result: result, savedAt: Date().timeIntervalSince1970)
            TFMetadataCache.save(metadataCache)
        }
    }

    private func restoreCachedMetadataAsync() async {
        guard metadataCache.isEmpty else { return }
        let loaded = await Task.detached(priority: .userInitiated) {
            TFMetadataCache.load()
        }.value
        guard !loaded.isEmpty else { return }
        metadataCache = loaded
        for (key, entry) in loaded where metadata[key] == nil {
            metadata[key] = entry.result
        }
    }

    private func restoreCachedMetadata() {
        guard metadataCache.isEmpty else { return }
        metadataCache = TFMetadataCache.load()
        for (key, entry) in metadataCache where metadata[key] == nil {
            metadata[key] = entry.result
        }
    }

    private func prefillFromSettings() {
        guard !manager.imported, !manager.appleIDLoggedIn, !manager.isLoggingIn else { return }
        guard let account = AppStore.this.selectedAccount else { return }
        if let loggedIn = manager.accountEmail, !loggedIn.isEmpty, loggedIn != account.email { return }
        if appleID.isEmpty { appleID = account.email }
        if applePassword.isEmpty,
           let saved = StoreRequest.shared.storedPassword(for: account.email),
           !saved.isEmpty {
            applePassword = saved
        }
    }

    private func submitLogin() {
        guard !manager.isLoggingIn else { return }
        focusTag = nil
        Task {
            await manager.login(email: appleID, password: applePassword)
            if manager.imported { applePassword = "" }
        }
    }

    private func submitCode() {
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count == 6 else { return }
        focusTag = nil
        manager.submitCode(value)
    }
}

private struct TestFlightBuildsSheet: View {
    let app: TestFlightApp
    @ObservedObject var manager: TestFlightDownloadManager
    var onDownloadStarted: (() -> Void)? = nil
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss
    @State private var downloadedBuildIDs: Set<String> = []
    @State private var expandedGroups: Set<String> = []

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidGlassBackdrop()
                    .environment(themeManager)

                ScrollView {
                    LazyVStack(spacing: 16) {
                        appHeader
                        appInfoCard
                        historyHint
                        content
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await manager.loadBuilds(for: app)
                    SoundEffects.play(.refresh)
                }
            }
            .navigationTitle("testflight_history_builds".localized)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("back".localized) { dismiss() }
                }
            }
            .task {
                downloadedBuildIDs = manager.downloadedBuildIDs(bundle: app.bundle)
                await manager.loadBuilds(for: app)
                downloadedBuildIDs = manager.downloadedBuildIDs(bundle: app.bundle)
            }
        }
    }

    private var appHeader: some View {
        HStack(spacing: 14) {
            ArtworkView(
                url: app.iconURL,
                pointSize: CGSize(width: 72, height: 72),
                placeholderColor: themeManager.accentColor.opacity(0.12),
                contentMode: .fill,
                cornerRadius: AppCorner.r(18),
                showsBorder: false,
                loadingAnimation: false
            )
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(18), style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(app.name)
                    .font(.app(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                    .lineLimit(1)
                if let developer = app.developerName, !developer.isEmpty {
                    Text(developer)
                        .font(.app(size: 13))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                }
                Text(app.bundle.isEmpty ? (app.appID ?? "") : app.bundle)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(themeManager.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .fill(themeManager.surfacePrimary.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .strokeBorder(themeManager.subtleFill(0.05), lineWidth: 0.5)
        )
    }

    private var appInfoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("tf_info_title".localized)
                .font(.app(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textSecondary)
                .padding(.leading, 4)

            let entries = appInfoEntries
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(entry.0)
                            .font(.app(size: 14))
                            .foregroundStyle(themeManager.textPrimary)
                        Spacer(minLength: 16)
                        Text(entry.1)
                            .font(.app(size: 14))
                            .foregroundStyle(themeManager.textSecondary)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if index < entries.count - 1 {
                        Rectangle()
                            .fill(themeManager.subtleFill(0.05))
                            .frame(height: 0.5)
                            .padding(.horizontal, 14)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                    .fill(themeManager.surfacePrimary.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                    .strokeBorder(themeManager.subtleFill(0.05), lineWidth: 0.5)
            )
        }
    }

    private var appInfoEntries: [(String, String)] {
        var rows: [(String, String)] = []
        func add(_ key: String, _ value: String?) {
            guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
            rows.append((key.localized, value))
        }

        let detail = app.detail
        let latest = manager.builds.first

        add("tf_info_developer", detail?.developerName ?? app.developerName)
        if let latest {
            add("tf_info_version", latest.versionSummary)
            if let size = latest.fileSizeBytes ?? detail?.fileSizeBytes {
                add("tf_info_size", ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
            }
            if let date = parseISO(latest.releaseDateISO) ?? parseISO(detail?.releaseDateISO) {
                add("tf_info_release_date", date.formatted(date: .long, time: .omitted))
            }
            if let date = parseISO(latest.expirationISO) ?? parseISO(detail?.expirationISO) {
                add("tf_info_expiration", date.formatted(date: .long, time: .shortened))
            }
        } else if let detail {
            add("tf_info_version", detail.versionSummary)
            if let size = detail.fileSizeBytes {
                add("tf_info_size", ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
            }
            if let date = parseISO(detail.releaseDateISO) {
                add("tf_info_release_date", date.formatted(date: .long, time: .omitted))
            }
            if let date = parseISO(detail.expirationISO) {
                add("tf_info_expiration", date.formatted(date: .long, time: .shortened))
            }
        }
        if let devices = detail?.supportedDevices, !devices.isEmpty {
            add("tf_info_compatibility", devices.joined(separator: "、"))
        }
        add("tf_info_email", detail?.supportEmail)

        return rows
    }

    private func parseISO(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private var historyHint: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textSecondary)
                .padding(.top, 2)

            Text("testflight_history_limit".localized)
                .font(.app(size: 12))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(12), style: .continuous)
                .fill(themeManager.surfacePrimary.opacity(0.45))
        )
    }

    @ViewBuilder
    private var content: some View {
        if manager.isLoadingBuilds && manager.trainGroups.isEmpty && manager.builds.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text("testflight_history_loading".localized)
                    .font(.app(size: 13))
                    .foregroundStyle(themeManager.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else if manager.trainGroups.isEmpty && manager.builds.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(themeManager.textSecondary)
                Text(manager.buildError ?? "testflight_no_builds".localized)
                    .font(.app(size: 13))
                    .foregroundStyle(themeManager.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
        } else {
            LazyVStack(spacing: 14) {
                ForEach(manager.trainGroups) { group in
                    TFVersionGroupCard(
                        manager: manager,
                        app: app,
                        group: group,
                        isExpanded: expandedGroups.contains(group.id),
                        downloadedBuildIDs: $downloadedBuildIDs,
                        onDownloadStarted: onDownloadStarted,
                        onToggle: { toggleGroup(group) }
                    )
                }
            }
        }
    }

    private func toggleGroup(_ group: TFTrainGroup) {
        if expandedGroups.contains(group.id) {
            expandedGroups.remove(group.id)
        } else {
            expandedGroups.insert(group.id)
            Task {
                await manager.loadBuildsForGroup(group, app: app)
                downloadedBuildIDs = manager.downloadedBuildIDs(bundle: app.bundle)
            }
        }
    }
}

private struct TFVersionGroupCard: View {
    @ObservedObject var manager: TestFlightDownloadManager
    let app: TestFlightApp
    let group: TFTrainGroup
    let isExpanded: Bool
    @Binding var downloadedBuildIDs: Set<String>
    var onDownloadStarted: (() -> Void)? = nil
    var onToggle: () -> Void

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var itemsAppeared = false
    @State private var expandedNotes: Set<String> = []

    private var groupBuilds: [TFBuild] {
        manager.builds.filter {
            !$0.isExpired
                && $0.shortVersion == group.version
                && $0.platform.lowercased().contains("ios")
        }
    }

    private var buildCount: Int {
        groupBuilds.isEmpty ? group.buildCount : groupBuilds.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(group.version)
                                .font(.app(size: 17, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(themeManager.textPrimary)
                            Text(String(format: "tf_build_count_fmt".localized, buildCount))
                                .font(.app(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(themeManager.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(themeManager.subtleFill(0.06)))
                            if group.platformList.count > 1 {
                                Text(group.platformList.map(Self.platformDisplayName).joined(separator: " · "))
                                    .font(.app(size: 11))
                                    .foregroundStyle(themeManager.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                        if let latest = latestBuild {
                            HStack(spacing: 6) {
                                Text(String(format: "tf_build_number_fmt".localized, latest.id))
                                if let date = latest.releaseDate {
                                    Text("·")
                                    Text(date, style: .relative)
                                }
                            }
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(themeManager.textTertiary)
                            .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(themeManager.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .animation(AppMotion.standard, value: isExpanded)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Rectangle()
                    .fill(themeManager.subtleFill(0.05))
                    .frame(height: 0.5)
                    .padding(.horizontal, 14)

                expandedContent
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .top)),
                        removal: .opacity
                    ))
                    .zIndex(1)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .fill(themeManager.surfacePrimary.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .strokeBorder(themeManager.subtleFill(0.05), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous))
        .animation(AppMotion.gentle, value: isExpanded)
        .onChange(of: isExpanded) { _, expanded in
            SoundEffects.play(expanded ? .pop : .dismiss)
            expanded ? playExpand() : retract()
        }
    }

    private var latestBuild: TFBuild? {
        groupBuilds.max { (Int($0.id) ?? 0) < (Int($1.id) ?? 0) }
    }

    private func playExpand() {
        guard !reduceMotion else {
            itemsAppeared = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            itemsAppeared = true
        }
    }

    private func retract() {
        itemsAppeared = false
    }

    @ViewBuilder
    private var expandedContent: some View {
        if groupBuilds.isEmpty {
            if manager.groupLoadFailures.contains(group.id) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(ThemeManager.shared.statusWarning)
                    Text("testflight_history_failed".localized)
                        .font(.app(size: 12))
                        .foregroundStyle(themeManager.textSecondary)
                    Spacer(minLength: 8)
                    Button {
                        SoundEffects.play(.tap)
                        Task {
                            await manager.loadBuildsForGroup(group, app: app)
                            downloadedBuildIDs = manager.downloadedBuildIDs(bundle: app.bundle)
                        }
                    } label: {
                        Text("retry".localized)
                            .font(.app(size: 12, weight: .semibold))
                            .foregroundStyle(themeManager.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("testflight_history_loading".localized)
                        .font(.app(size: 12))
                        .foregroundStyle(themeManager.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        } else {
            VStack(spacing: 8) {
                ForEach(Array(groupBuilds.enumerated()), id: \.element.id) { index, build in
                    buildCard(build)
                        .opacity(itemsAppeared ? 1 : 0)
                        .offset(y: itemsAppeared ? 0 : 6)
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.25).delay(Double(index) * 0.035),
                            value: itemsAppeared
                        )
                }
            }
        }
    }

    private static func platformDisplayName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "ios": return "iOS"
        case "osx", "macos": return "macOS"
        case "appletvos", "tvos": return "Apple TV"
        case "xros", "visionos": return "visionOS"
        case "watchos": return "watchOS"
        default: return raw.uppercased()
        }
    }

    private func buildCard(_ build: TFBuild) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(build.versionSummary)
                    .font(.app(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)

                if build.isExpired {
                    Text("testflight_expired".localized)
                        .font(.app(size: 9, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                        .foregroundStyle(themeManager.textSecondary)
                } else if let days = build.daysRemaining {
                    Text(days <= 0 ? "tf_expires_today".localized : String(format: "tf_expires_days_fmt".localized, days))
                        .font(.app(size: 9, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill((days <= 7 ? ThemeManager.shared.statusWarning : ThemeManager.shared.statusSuccess).opacity(0.14)))
                        .foregroundStyle(days <= 7 ? ThemeManager.shared.statusWarning : ThemeManager.shared.statusSuccess)
                }
                if downloadedBuildIDs.contains(build.id) {
                    Text("tf_downloaded".localized)
                        .font(.app(size: 9, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(themeManager.accentColor.opacity(0.14)))
                        .foregroundStyle(themeManager.accentForeground)
                }

                Spacer(minLength: 6)

                if manager.downloadingBuildID == build.id {
                    ProgressView()
                        .scaleEffect(0.85)
                        .frame(width: 32, height: 28)
                } else {
                    Button {
                        manager.startDownloadFromUI(app: app, buildID: build.id)
                        onDownloadStarted?()
                    } label: {
                        Label("testflight_download".localized, systemImage: "arrow.down.circle.fill")
                            .font(.app(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(themeManager.accentColor)
                    .controlSize(.small)
                    .disabled(build.isExpired || !build.platform.lowercased().contains("ios") || manager.downloadingBuildID == build.id)
                }
            }

            HStack(spacing: 6) {
                Label(String(format: "tf_build_number_fmt".localized, build.id), systemImage: "hammer.fill")
                if !build.platform.isEmpty {
                    Text("·")
                    Text(build.platform.uppercased())
                }
                if let date = build.releaseDate {
                    Text("·")
                    Text(date, style: .relative)
                }
                if let size = build.fileSizeBytes {
                    Text("·")
                    Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(themeManager.textTertiary)
            .lineLimit(1)

            if let notes = build.whatsNew?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                TFBuildNotesSection(
                    notes: notes,
                    isExpanded: expandedNotes.contains(build.id),
                    toggle: {
                        if expandedNotes.contains(build.id) {
                            expandedNotes.remove(build.id)
                        } else {
                            expandedNotes.insert(build.id)
                        }
                    }
                )
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(12), style: .continuous)
                .fill(themeManager.subtleFill(0.06))
        )
    }
}

private struct TFNotesWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct TFBuildNotesSection: View {
    let notes: String
    let isExpanded: Bool
    let toggle: () -> Void
    @Environment(ThemeManager.self) private var themeManager
    @State private var width: CGFloat = 0

    private var measureFont: UIFont {
        if AppFontResolver.activeFamily.hasNativeFont {
            return UIFont.preferredFont(forTextStyle: .footnote)
        }
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont.app(size: 13))
    }

    private var isTruncated: Bool {
        guard width > 0 else { return false }
        let rect = (notes as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: measureFont],
            context: nil
        )
        return rect.height > measureFont.lineHeight * 3 + 1.5
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(notes)
                .font(.app(size: 12))
                .foregroundStyle(themeManager.textSecondary)
                .lineLimit(isExpanded ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: TFNotesWidthKey.self, value: proxy.size.width)
                    }
                )
            if isTruncated {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Button(action: toggle) {
                        Text(isExpanded ? "toasts_collapse".localized : "a11y_more".localized)
                            .font(.app(size: 12, weight: .medium))
                            .foregroundStyle(themeManager.accentColor)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onPreferenceChange(TFNotesWidthKey.self) { value in
            width = value
        }
    }
}

private struct TestFlightRegionSheet: View {
    @ObservedObject var manager: TestFlightDownloadManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""

    private var allRegions: [String] {
        Apple.storeFrontCodeMap.keys.sorted {
            CountryHelpers.countryName($0).localizedStandardCompare(CountryHelpers.countryName($1)) == .orderedAscending
        }
    }

    private var filteredRegions: [String] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return allRegions }
        return allRegions.filter { code in
            code.localizedCaseInsensitiveContains(keyword)
                || CountryHelpers.countryName(code).localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button {
                        manager.setPreferredRegion("")
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "globe")
                                .foregroundStyle(themeManager.accentForeground)
                            Text("testflight_region_auto".localized)
                                .foregroundStyle(themeManager.textPrimary)
                            Spacer(minLength: 6)
                            if manager.preferredRegion.isEmpty {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(themeManager.accentForeground)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("testflight_region_hint".localized)
                        .foregroundStyle(themeManager.textSecondary)
                }

                Section {
                    ForEach(filteredRegions, id: \.self) { code in
                        Button {
                            manager.setPreferredRegion(code)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Text(CountryHelpers.flag(country: code))
                                Text(CountryHelpers.countryName(code))
                                    .foregroundStyle(themeManager.textPrimary)
                                Spacer(minLength: 6)
                                Text(code)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(themeManager.textSecondary)
                                if code == manager.preferredRegion {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(themeManager.accentForeground)
                                }
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                } header: {
                    Text("testflight_region".localized)
                        .foregroundStyle(themeManager.textSecondary)
                }
            }
            .listStyle(.insetGrouped)
            .glassListBackground()
            .searchable(text: $query)
            .navigationTitle("testflight_region".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("back".localized) {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct TestFlightAccountsSheet: View {
    @ObservedObject var manager: TestFlightDownloadManager
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section {
                    if manager.savedAccountEmails.isEmpty {
                        Text("sign_in_apple_id".localized)
                            .foregroundStyle(themeManager.textSecondary)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(manager.savedAccountEmails, id: \.self) { email in
                            Button {
                                Task {
                                    await manager.switchAccount(email: email)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "person.crop.circle")
                                    Text(email)
                                        .lineLimit(1)
                                        .foregroundStyle(themeManager.textPrimary)
                                    Spacer(minLength: 6)
                                    if email == manager.accountEmail?.lowercased() {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(themeManager.accentForeground)
                                    }
                                }
                            }
                            .swipeActions {
                                if email != manager.accountEmail?.lowercased() {
                                    Button {
                                        IslandGenie.swallow(id: "tf-account-\(email)", cornerRadius: 12)
                                        Task { await manager.deleteSavedAccount(email: email) }
                                    } label: {
                                        Text("delete".localized)
                                    }
                                    .tint(ThemeManager.shared.statusDanger)
                                }
                            }
                            .islandGenieAnchor("tf-account-\(email)", cornerRadius: 12)
                            .listRowBackground(Color.clear)
                        }
                    }
                } header: {
                    Text("switch_account".localized)
                        .foregroundStyle(themeManager.textSecondary)
                }

                Section {
                    Button {
                        Task {
                            await manager.beginAddAccount()
                            dismiss()
                        }
                    } label: {
                        Label("add_account".localized, systemImage: "person.badge.plus")
                    }
                    .listRowBackground(Color.clear)

                    Button(role: .destructive) {
                        Task {
                            await manager.logoutCurrentAccount()
                            dismiss()
                        }
                    } label: {
                        Text("sign_out".localized)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .glassListBackground()
            .navigationTitle("apple_id".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("back".localized) {
                        dismiss()
                    }
                }
            }
        }
    }
}

private extension TFBuild {
    var expirationDate: Date? {
        guard let expirationISO else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: expirationISO) ?? ISO8601DateFormatter().date(from: expirationISO)
    }

    var daysRemaining: Int? {
        guard let date = expirationDate, date > Date() else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: date).day ?? 0
        // Under 24h reports 0 so the "expires today" branch can show.
        return max(0, days)
    }
}
