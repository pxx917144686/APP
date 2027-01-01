import Observation
import SwiftUI
import UIKit
import QuartzCore
import Nuke

struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct VersionNotesWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct VersionNotesSection: SwiftUI.View {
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

    var body: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 6) {
            Text(notes)
                .font(.app(.footnote))
                .foregroundStyle(themeManager.textSecondary)
                .lineLimit(isExpanded ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: VersionNotesWidthKey.self, value: proxy.size.width)
                    }
                )
            if isTruncated {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Button(action: toggle) {
                        Text(isExpanded ? "toasts_collapse".localized : "a11y_more".localized)
                            .font(.app(size: 13, weight: .medium))
                            .foregroundStyle(themeManager.accentColor)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onPreferenceChange(VersionNotesWidthKey.self) { value in
            width = value
        }
    }
}

struct UIKitTextField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var onEditingChanged: ((Bool) -> Void)?
    var onCommit: (() -> Void)?
    var onTextChange: ((String) -> Void)?

    func makeUIView(context: Context) -> UITextField {
        let textField = UITextField(frame: CGRect(x: 0, y: 0, width: 200, height: 34))
        textField.placeholder = placeholder
        textField.font = .systemFont(ofSize: 17)
        textField.textColor = .label
        textField.clearButtonMode = .never
        textField.autocorrectionType = .no
        textField.autocapitalizationType = .none
        textField.spellCheckingType = .no
        textField.returnKeyType = .search
        textField.enablesReturnKeyAutomatically = true
        textField.delegate = context.coordinator
        textField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        textField.setContentCompressionResistancePriority(.required, for: .vertical)
        textField.setContentHuggingPriority(.required, for: .vertical)
        textField.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textDidChange(_:)),
            for: .editingChanged
        )
        return textField
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
        if uiView.placeholder != placeholder {
            uiView.placeholder = placeholder
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UITextFieldDelegate {
        var parent: UIKitTextField

        init(_ parent: UIKitTextField) {
            self.parent = parent
        }

        @objc func textDidChange(_ textField: UITextField) {
            let newText = textField.text ?? ""
            if parent.text != newText {
                parent.text = newText
                parent.onTextChange?(newText)
            }
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.onEditingChanged?(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.onEditingChanged?(false)
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onCommit?()
            textField.resignFirstResponder()
            return true
        }
    }
}

struct SearchTimeoutError: Error {}

final class SearchResultCache: @unchecked Sendable {
    static let shared = SearchResultCache()
    private let lock = UnfairLock()
    private var memory: [String: [iTunesSearchResult]] = [:]
    private var order: [String] = []
    private let maxEntries = 40
    private let maxAge: TimeInterval = 2 * 60 * 60

    func get(_ key: String) -> [iTunesSearchResult]? {
        lock.lock()
        if let hit = memory[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let persisted = DiskCache.shared.read([iTunesSearchResult].self, key: "search_\(key)", maxAge: maxAge),
              !persisted.isEmpty else { return nil }
        lock.lock(); memory[key] = persisted; lock.unlock()
        return persisted
    }

    func set(_ results: [iTunesSearchResult], for key: String) {
        guard !results.isEmpty else { return }

        lock.lock()
        memory[key] = results
        order.removeAll { $0 == key }
        order.append(key)
        var evicted: [String] = []
        while order.count > maxEntries {
            let old = order.removeFirst()
            memory.removeValue(forKey: old)
            evicted.append(old)
        }
        lock.unlock()

        DiskCache.shared.write(results, key: "search_\(key)")
        for old in evicted { DiskCache.shared.remove(key: "search_\(old)") }
    }

}

final class VersionListCache: @unchecked Sendable {
    static let shared = VersionListCache()
    private let lock = UnfairLock()
    private var storage: [Int: [StoreAppVersion]] = [:]
    private let maxAge: TimeInterval = 6 * 60 * 60

    private func diskKey(_ trackId: Int) -> String { "versions_\(trackId)" }

    static func isUsable(_ versions: [StoreAppVersion]) -> Bool {
        versions.count > 1 || versions.contains { !$0.versionId.isEmpty }
    }

    func get(_ trackId: Int) -> [StoreAppVersion]? {
        lock.lock()
        if let hit = storage[trackId] {
            lock.unlock()
            return Self.isUsable(hit) ? hit : nil
        }
        lock.unlock()

        guard let persisted = DiskCache.shared.read([StoreAppVersion].self, key: diskKey(trackId), maxAge: maxAge),
              Self.isUsable(persisted) else { return nil }
        lock.lock(); storage[trackId] = persisted; lock.unlock()
        return persisted
    }

    func set(_ versions: [StoreAppVersion], for trackId: Int) {
        guard Self.isUsable(versions) else { return }
        lock.lock(); storage[trackId] = versions; lock.unlock()
        DiskCache.shared.write(versions, key: diskKey(trackId))
    }

}

func withTimeout<T>(seconds: Double, operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in

        group.addTask {
            try await operation()
        }

        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw SearchTimeoutError()
        }

        defer { group.cancelAll() }

        guard let result = try await group.next() else { throw SearchTimeoutError() }
        return result
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        y += rowHeight
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

@Observable
final class ScrollVelocityTracker {
    @ObservationIgnored private var lastOffset: CGFloat = 0
    @ObservationIgnored private var lastTime: CFTimeInterval = CACurrentMediaTime()
    @ObservationIgnored private var lastFlip: CFTimeInterval = 0
    @ObservationIgnored private var lastSettle: CFTimeInterval = 0
    @ObservationIgnored private var sessionStart: CFTimeInterval = 0
    @ObservationIgnored private var fastStreak = 0
    @ObservationIgnored private var slowStreak = 0
    private(set) var isFast = false

    @ObservationIgnored private lazy var settleTimer: DispatchSourceTimer = {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .distantFuture)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.fastStreak = 0
            self.slowStreak = 0
            if self.isFast { self.isFast = false }
        }
        timer.resume()
        return timer
    }()

    func update(offset: CGFloat, threshold: CGFloat = 320) {

        if offset < -1 {
            fastStreak = 0
            slowStreak = 0
            lastOffset = offset
            lastTime = CACurrentMediaTime()
            return
        }
        let now = CACurrentMediaTime()
        let timeDiff = now - lastTime
        guard timeDiff > 0.016 else { return }

        let newSession = timeDiff > 0.2
        let velocity: CGFloat = newSession ? 0 : abs(offset - lastOffset) / timeDiff
        if newSession { sessionStart = now }
        lastOffset = offset
        lastTime = now

        if newSession || now - lastSettle > 0.1 {
            lastSettle = now
            settleTimer.schedule(deadline: .now() + 0.35)
        }

        if isFast {
            fastStreak = 0
            slowStreak = 0
            return
        }

        fastStreak = velocity > threshold ? fastStreak + 1 : 0

        if now - lastFlip > 0.2, now - sessionStart > 0.12, fastStreak >= 3 {
            lastFlip = now
            isFast = true
        }
    }

    func reset() {
        settleTimer.schedule(deadline: .now())
        fastStreak = 0
        slowStreak = 0
        if isFast { isFast = false }
    }
}

struct SearchView: SwiftUI.View {
    @AppStorage("searchKey") var searchKey = ""
    @AppStorage("searchHistory") var searchHistoryData = Data()
    @FocusState var searchKeyFocused
    @State var searchType = DeviceFamily.phone
    @Environment(ThemeManager.self) var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @EnvironmentObject var appStore: AppStore
    @State var searching = false

    @State var showLoginSheet = false
    @State var showAccountSheet = false
    @State private var showPurchasedSheet = false
    @State var showDirectSheet = false
    @State var directInput = ""
    @State var dbEntries: [DelistedAppDatabase.Entry] = []
    @State var delistedFilter = ""
    @State var delistedRemaining = 0
    @State var isRescanningDelisted = false
    @State private var delistedLoadTask: Task<Void, Never>?
    @State private var showAppIDSheet = false
    @State private var appIDQuery = ""
    @State private var appIDResults: [iTunesSearchResult] = []
    @State private var isLookingUpAppID = false
    @State private var appIDLookupError: String?

    @State var isDownloading = false

    @State var purchasingTrackId: Int?
    @State private var purchasedTrackIds: Set<Int> = []

    @State var searchResult: [iTunesSearchResult] = []
    @State var legacyResults: [iTunesSearchResult] = []
    private let pageSize = 50
    @State var searchHistory: [String] = []
    @State var searchError: String? = nil
    @State var searchSuggestions: [String] = []
    @State var isFetchingSuggestions: Bool = false
    @State var showSearchSuggestions = false
    @StateObject private var suggestionsDebounce = Debounce(delay: 0.1)
    private let searchSuggestionsCache = LRUCache<String, [String]>(capacity: 50)
    @StateObject var vm = AppStore.this
    @State private var scrollTracker = ScrollVelocityTracker()
    @State private var searchGeneration = 0

    @State var showVersionPicker = false
    @State var selectedApp: iTunesSearchResult?
    @State var availableVersions: [StoreAppVersion] = []
    @State var versionHistory: [iTunesClient.AppVersionInfo] = []
    @State private var expandedNotes: Set<UUID> = []

    @State private var showPurchaseAlert: Bool = false
    @State private var purchaseAlertText: String = ""
    @State var isLoadingVersions = false
    @State var versionError: String?
    @State private var versionsLoadGeneration = 0
    var body: some SwiftUI.View {
        NavigationStack {
            ZStack {
                LiquidGlassBackdrop()
                    .environment(themeManager)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    ScrollView(.vertical, showsIndicators: false) {
                        searchResultsSection
                            .modifier(ScrollOffsetReporter(tracker: scrollTracker, space: "scroll"))
                    }
                    .modifier(ScrollOffsetObserver(tracker: scrollTracker))
                    .modifier(FastScrollEnvironment(tracker: scrollTracker))
                    .scrollDismissesKeyboard(.immediately)
                    .scrollBounceBehavior(.basedOnSize)
                    .coordinateSpace(name: "scroll")
                    .refreshable {
                        if !searchKey.isEmpty {
                            await performSearch(announce: false)
                            SoundEffects.play(.refresh)
                        }
                    }
                    .safeAreaInset(edge: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            GlassNavigationHeader(title: "")
                            modernSearchBar
                                .padding(.horizontal, 16)
                        }
                        .glassTopBackground()
                    }
                    .modifier(HideTopScrollEdgeEffect())
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showVersionPicker) {
                versionPickerSheet
                    .environmentObject(appStore)
                    .environment(themeManager)
            }
            .sheet(isPresented: $showPurchasedSheet) {
                NavigationView {
                    PurchasedView(onClose: { showPurchasedSheet = false })
                        .environmentObject(appStore)
                        .environment(themeManager)
                        .navigationTitle("tab_purchased".localized)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("back".localized) { showPurchasedSheet = false }
                            }
                        }
                }
                .navigationViewStyle(.stack)
            }
            .sheet(isPresented: $showAccountSheet) {
                AccountSheetView()
                    .environmentObject(appStore)
                    .environment(themeManager)
            }
            .sheet(isPresented: $showDirectSheet) {
                directEntrySheet
                    .environmentObject(appStore)
                    .environment(themeManager)
            }
            .sheet(isPresented: $showAppIDSheet) {
                appIDLookupSheet
                    .environmentObject(appStore)
                    .environment(themeManager)
            }
            .sheet(isPresented: $showLoginSheet) {
                AddAccountView()
                    .environmentObject(appStore)
                    .environment(themeManager)
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            loadSearchHistory()
            if let autoTerm = UserDefaults.standard.string(forKey: "autoSearch"), !autoTerm.isEmpty {
                UserDefaults.standard.removeObject(forKey: "autoSearch")
                searchKey = autoTerm
                Task { await performSearch() }
            }
        }
        .onDisappear {
            scrollTracker.reset()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ForceRefreshUI"))) { _ in
        }
        .alert("tips".localized, isPresented: $showPurchaseAlert) {
            Button("got_it".localized, role: .cancel) {}
        } message: {
            Text(purchaseAlertText)
        }
    }

    var modernSearchBar: some SwiftUI.View {
        VStack(spacing: 12) {
            ViscousSearchControl(
                showsClear: !searchKey.isEmpty,
                height: 50,
                gap: 12,
                onClear: {
                    SoundEffects.play(.dismiss)
                    withAnimation(AppMotion.quick) {
                        clearSearch()
                    }
                }
            ) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(themeManager.textPrimary)
                UIKitTextField(
                    text: $searchKey,
                    placeholder: "search_placeholder".localized,
                    onEditingChanged: { isFocused in
                        searchKeyFocused = isFocused
                        if isFocused, !searchKey.isEmpty {
                            showSearchSuggestions = true
                            searchSuggestions = getSearchSuggestions(for: searchKey)
                            if let cached = searchSuggestionsCache.value(forKey: searchKey) {
                                let combined = Array(Set((searchSuggestions + cached))).sorted()
                                searchSuggestions = combined
                            }
                        }
                    },
                    onCommit: {
                        showSearchSuggestions = false
                        Task {
                            await performSearch()
                        }
                    },
                    onTextChange: { newValue in
                        if !newValue.isEmpty {
                            showSearchSuggestions = true

                            searchSuggestions = getSearchSuggestions(for: newValue)

                            if let cached = searchSuggestionsCache.value(forKey: newValue) {
                                let combined = Array(Set((searchSuggestions + cached))).sorted()
                                searchSuggestions = combined
                            }

                            suggestionsDebounce.execute {
                                Task { await fetchRemoteSuggestions(for: newValue) }
                            }
                        } else {
                            suggestionsDebounce.cancel()
                            showSearchSuggestions = false
                            searchSuggestions = []
                        }
                    }
                )
                .frame(maxWidth: .infinity)
                .frame(height: 22)
            }
            .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(DeviceFamily.allCases, id: \.self) { type in
                        Button {
                            SoundEffects.play(.swish)
                            searchType = type
                        } label: {
                            HStack {
                                Image(systemName: "iphone")
                                Text(type.displayName)
                                if searchType == type {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "iphone")
                            .font(.system(size: 14, weight: .medium))
                        Text(searchType.displayName)
                            .font(.app(.caption))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(themeManager.accentForeground)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                }

                Button(action: {
                    SoundEffects.play(.swish)
                    delistedLoadTask?.cancel()
                    delistedLoadTask = Task { await loadDelistedData() }
                    showDirectSheet = true
                }) {
                    Text("delisted_apps_short".localized)
                        .font(.app(size: 13, weight: .medium))
                        .foregroundColor(themeManager.accentForeground)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("legacy_apps_delisted".localized)

                Button(action: {
                    SoundEffects.play(.swish)
                    showPurchasedSheet = true
                }) {
                    Text("tab_purchased".localized)
                        .font(.app(size: 13, weight: .medium))
                        .foregroundColor(themeManager.accentForeground)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("tab_purchased".localized)

                Button(action: {
                    SoundEffects.play(.swish)
                    appIDResults = []
                    appIDLookupError = nil
                    appIDQuery = ""
                    showAppIDSheet = true
                }) {
                    Text("app_id_lookup".localized)
                        .font(.app(size: 13, weight: .medium))
                        .foregroundColor(themeManager.accentForeground)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("app_id_lookup".localized)

            }
            .padding(.horizontal, 16)
            }
            .padding(.bottom, 8)
        }
        .padding(.top, 8)
    }

    var searchResultsSection: some SwiftUI.View {
        LazyVStack(spacing: 16) {
            if !searchResult.isEmpty {
                currentAccountIndicator

                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(format: "x_results_found".localized, String(searchResult.count)))
                            .font(.app(.title2))
                            .foregroundColor(themeManager.textPrimary)
                            .animation(.snappy, value: searchResult.count)
                    }
                    Spacer()

                }
                .padding(.horizontal, 16)
            }

            if let error = searchError {
                searchErrorView(error: error)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else if searching {
                searchingIndicator
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else if searchResult.isEmpty {
                if legacyResults.isEmpty {
                    emptyStateView
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    legacyResultsHeader
                    ForEach(Array(legacyResults.enumerated()), id: \.element.trackId) { index, item in
                        resultCardView(item: item)
                            .transition(AppMotion.rowTransition(index: index))
                    }
                    .padding(.horizontal, 24)
                }
            } else {
                ForEach(Array(searchResult.enumerated()), id: \.element.trackId) { index, item in
                    resultCardView(item: item)
                        .transition(AppMotion.rowTransition(index: index))
                }
                .padding(.horizontal, 16)
                if !legacyResults.isEmpty {
                    legacyResultsHeader
                    ForEach(Array(legacyResults.enumerated()), id: \.element.trackId) { index, item in
                        resultCardView(item: item)
                            .transition(AppMotion.rowTransition(index: index))
                    }
                    .padding(.horizontal, 24)
                }
            }
        }
        .animation(AppMotion.standard, value: searching)
        .animation(AppMotion.standard, value: searchResult.isEmpty)
        .animation(AppMotion.standard, value: legacyResults.isEmpty)
        .animation(AppMotion.standard, value: searchError)
    }

    var legacyResultsHeader: some SwiftUI.View {
        HStack {
            Text("legacy_apps_delisted".localized)
                .font(.title3.bold())
                .foregroundColor(themeManager.textPrimary)
            Spacer()
            Text("\(legacyResults.count)")
                .font(.app(.caption))
                .foregroundColor(themeManager.textSecondary)
                .animation(.snappy, value: legacyResults.count)
        }
        .padding(.horizontal, 16)
    }

    struct ProIDHistoryVersion {
        let version: String
        let versionId: String
        let releaseDate: Date?
        let fileSize: Int64?
        init(version: String, versionId: String, releaseDate: Date? = nil, fileSize: Int64? = nil) {
            self.version = version
            self.versionId = versionId
            self.releaseDate = releaseDate
            self.fileSize = fileSize
        }
    }

    nonisolated func fetchProIDHistory(trackId: Int) async -> [ProIDHistoryVersion] {
        let list = await VersionSources.fetch(appID: String(trackId))
        return list.map { ProIDHistoryVersion(version: $0.version, versionId: $0.versionId, releaseDate: $0.releaseDate, fileSize: $0.fileSize) }
    }
    func fetchLegacyApps(term: String, exclude: Set<String>) async -> [iTunesSearchResult] {
        var results: [iTunesSearchResult] = []
        var seen = Set<Int>()
        let region = appStore.selectedAccount?.countryCode ?? "US"

        var searchRegions = [region.lowercased()]
        if !searchRegions.contains("us") { searchRegions.append("us") }
        if let termEnc = term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            for searchRegion in searchRegions {
                guard let url = URL(string: "https://app.agzy.cn/searchApp?country=\(searchRegion)&name=\(termEnc)&limit=15") else { continue }
                var req = URLRequest(url: url)
                req.timeoutInterval = 12
                req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                guard let (data, _) = try? await URLSession.shared.data(for: req),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      (obj["code"] as? Int) == 200,
                      let arr = obj["data"] as? [[String: Any]] else { continue }

                var candidates: [AgzyCandidate] = []
                for item in arr.prefix(15) {
                    if let candidate = Self.agzyCandidate(from: item) {
                        candidates.append(candidate)
                    }
                }

                let hits = await withTaskGroup(of: iTunesSearchResult?.self) { group -> [iTunesSearchResult] in
                    for candidate in candidates {
                        group.addTask {
                            let available = await Self.isAppAvailable(id: candidate.appId, region: region)
                            return available ? nil : candidate.toSearchResult()
                        }
                    }
                    var acc: [iTunesSearchResult] = []
                    for await value in group {
                        if let value { acc.append(value) }
                    }
                    return acc
                }

                for hit in hits where !seen.contains(hit.trackId) {
                    seen.insert(hit.trackId)
                    results.append(hit)

                    DelistedAppDatabase.upsert(.init(
                        bundleId: hit.bundleId.isEmpty ? "agzy:\(hit.trackId)" : hit.bundleId,
                        trackId: hit.trackId,
                        name: hit.trackName,
                        aliases: [],
                        artistName: hit.artistName,
                        version: hit.version,
                        iconURL: hit.artworkUrl512 ?? hit.artworkUrl100,
                        ownedEmail: nil, source: "agzy",
                        discoveredAt: Date(), lastCheckedAt: Date(), live: false))
                }
            }
        }

        for entry in DelistedAppDatabase.search(term: term) {
            guard entry.trackId > 0, !seen.contains(entry.trackId),
                  !exclude.contains(entry.bundleId) else { continue }
            var candidate = entry
            var req = URLRequest(url: URL(string: "https://itunes.apple.com/lookup?id=\(candidate.trackId)&country=\(region)")!)
            req.timeoutInterval = 12
            if let (ldata, _) = try? await URLSession.shared.data(for: req),
               let lobj = try? JSONSerialization.jsonObject(with: ldata) as? [String: Any],
               let larr = lobj["results"] as? [[String: Any]], let first = larr.first,
               let decoded = try? JSONDecoder().decode(iTunesSearchResult.self, from: JSONSerialization.data(withJSONObject: first)) {

                if seen.insert(decoded.trackId).inserted { results.append(decoded) }
                candidate.live = true
                candidate.lastCheckedAt = Date()
                DelistedAppDatabase.upsert(candidate)
                continue
            }

            candidate.live = false
            candidate.lastCheckedAt = Date()
            DelistedAppDatabase.upsert(candidate)
            if seen.insert(candidate.trackId).inserted {
                results.append(Self.delistedResult(fromDB: candidate))
            }
        }
        return results
    }
    private struct AgzyCandidate: Sendable {
        let appId: Int
        let name: String
        let artistName: String
        let icon: String?
        let version: String
        let price: String?
        let summary: String?
        func toSearchResult() -> iTunesSearchResult {
            iTunesSearchResult(
                trackId: appId,
                trackName: name,
                artistName: artistName,
                bundleId: "",
                version: version,
                formattedPrice: price,
                price: 0.0,
                currency: nil,
                trackViewUrl: "https://apps.apple.com/app/id\(appId)",
                artworkUrl60: icon, artworkUrl100: icon, artworkUrl512: icon,
                screenshotUrls: nil, ipadScreenshotUrls: nil,
                description: summary, releaseNotes: nil,
                sellerName: artistName, genres: nil, primaryGenreName: nil, contentAdvisoryRating: nil,
                averageUserRating: nil, userRatingCount: nil, fileSizeBytes: nil, minimumOsVersion: nil,
                currentVersionReleaseDate: nil, releaseDate: nil, isGameCenterEnabled: nil,
                supportedDevices: nil, languageCodesISO2A: nil, advisories: nil, features: nil)
        }
    }
    private static func agzyCandidate(from item: [String: Any]) -> AgzyCandidate? {
        guard let appId = intValue(item["appId"]), appId > 0 else { return nil }
        let name = (item["name"] as? String) ?? ""
        guard !name.isEmpty else { return nil }
        return AgzyCandidate(
            appId: appId,
            name: name,
            artistName: (item["artistName"] as? String) ?? "",
            icon: item["pic"] as? String,
            version: (item["version"] as? String) ?? "",
            price: item["price"] as? String,
            summary: (item["description"] as? String)?.replacingOccurrences(of: "<br>", with: "\n")
        )
    }
    nonisolated private static func intValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }
    private static func isAppAvailable(id: Int, region: String) async -> Bool {
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(id)&country=\(region.lowercased())") else { return true }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return true
        }
        return ((obj["resultCount"] as? Int) ?? 0) > 0
    }
    private static func delistedResult(fromDB entry: DelistedAppDatabase.Entry) -> iTunesSearchResult {
        let icon = entry.iconURL
            ?? PurchasedIconCache.shared.icon(for: String(entry.trackId))?.absoluteString
        let bundleId = entry.bundleId.hasPrefix("bundled:") ? "" : entry.bundleId
        return iTunesSearchResult(
            trackId: entry.trackId,
            trackName: entry.name,
            artistName: entry.artistName,
            bundleId: bundleId,
            version: entry.version ?? "",
            formattedPrice: nil, price: 0.0, currency: nil,
            trackViewUrl: entry.trackId > 0 ? "https://apps.apple.com/app/id\(entry.trackId)" : "",
            artworkUrl60: icon, artworkUrl100: icon, artworkUrl512: icon,
            screenshotUrls: nil, ipadScreenshotUrls: nil, description: nil, releaseNotes: nil,
            sellerName: nil, genres: nil, primaryGenreName: nil, contentAdvisoryRating: nil,
            averageUserRating: nil, userRatingCount: nil, fileSizeBytes: nil, minimumOsVersion: nil,
            currentVersionReleaseDate: nil, releaseDate: nil, isGameCenterEnabled: nil,
            supportedDevices: nil, languageCodesISO2A: nil, advisories: nil, features: nil)
    }
    private static func directoryEntry(fromAppdbMetadata metadata: [String: Any]?, bundleId: String) -> DirectoryEntry? {
        guard let metadata else { return nil }
        let name = (metadata["name"] as? String)
            ?? (metadata["trackName"] as? String)
            ?? (metadata["itemName"] as? String) ?? ""
        guard !name.isEmpty else { return nil }
        let version = (metadata["version"] as? String) ?? (metadata["trackVersion"] as? String)
        let icon = (metadata["icon"] as? String)
            ?? (metadata["icon512"] as? String)
            ?? (metadata["artwork"] as? String)
            ?? (metadata["artworkUrl512"] as? String)
        var trackId: Int?
        for key in ["trackId", "itemId", "id"] {
            if let v = metadata[key] as? Int { trackId = v; break }
            if let s = metadata[key] as? String, let v = Int(s), v > 0 { trackId = v; break }
        }
        return DirectoryEntry(bundleId: bundleId, name: name, trackId: trackId,
                              version: version, iconURL: icon, updatedAt: Date())
    }
    private static func legacyResult(from entry: DirectoryEntry) -> iTunesSearchResult? {
        guard !entry.name.isEmpty else { return nil }
        return iTunesSearchResult(
            trackId: entry.trackId ?? 0,
            trackName: entry.name,
            artistName: nil,
            bundleId: entry.bundleId,
            version: entry.version ?? "",
            formattedPrice: nil, price: 0.0, currency: nil,
            trackViewUrl: "https://apps.apple.com/app/id\(entry.trackId ?? 0)",
            artworkUrl60: entry.iconURL, artworkUrl100: entry.iconURL, artworkUrl512: entry.iconURL,
            screenshotUrls: nil, ipadScreenshotUrls: nil, description: nil, releaseNotes: nil,
            sellerName: nil, genres: nil, primaryGenreName: nil, contentAdvisoryRating: nil,
            averageUserRating: nil, userRatingCount: nil, fileSizeBytes: nil, minimumOsVersion: nil,
            currentVersionReleaseDate: nil, releaseDate: nil, isGameCenterEnabled: nil,
            supportedDevices: nil, languageCodesISO2A: nil, advisories: nil, features: nil)
    }
    static func resolveDelistedApp(_ app: iTunesSearchResult) async -> iTunesSearchResult {
        guard app.bundleId.isEmpty, app.trackId > 0,
              let url = URL(string: "https://app.agzy.cn/searchVersion?appid=\(app.trackId)") else { return app }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return app }
        let bundleId = (obj["bundleId"] as? String) ?? ""
        guard !bundleId.isEmpty else { return app }
        let latestVersion = (obj["version"] as? String) ?? ""
        let resolvedName = (obj["name"] as? String) ?? ""
        let icon = app.artworkUrl512 ?? app.artworkUrl100 ?? app.artworkUrl60
        return iTunesSearchResult(
            trackId: app.trackId,
            trackName: app.trackName.isEmpty ? resolvedName : app.trackName,
            artistName: app.artistName,
            bundleId: bundleId,
            version: app.version.isEmpty ? latestVersion : app.version,
            formattedPrice: app.formattedPrice,
            price: app.price,
            currency: app.currency,
            trackViewUrl: app.trackViewUrl,
            artworkUrl60: app.artworkUrl60 ?? icon,
            artworkUrl100: app.artworkUrl100 ?? icon,
            artworkUrl512: icon,
            screenshotUrls: app.screenshotUrls,
            ipadScreenshotUrls: app.ipadScreenshotUrls,
            description: app.description,
            releaseNotes: app.releaseNotes,
            sellerName: app.sellerName,
            genres: app.genres,
            primaryGenreName: app.primaryGenreName,
            contentAdvisoryRating: app.contentAdvisoryRating,
            averageUserRating: app.averageUserRating,
            userRatingCount: app.userRatingCount,
            fileSizeBytes: app.fileSizeBytes,
            minimumOsVersion: app.minimumOsVersion,
            currentVersionReleaseDate: app.currentVersionReleaseDate,
            releaseDate: app.releaseDate,
            isGameCenterEnabled: app.isGameCenterEnabled,
            supportedDevices: app.supportedDevices,
            languageCodesISO2A: app.languageCodesISO2A,
            advisories: app.advisories,
            features: app.features
        )
    }
    static func placeholderResult(trackId: Int) -> iTunesSearchResult {
        iTunesSearchResult(
            trackId: trackId, trackName: "", artistName: nil, bundleId: "", version: "",
            formattedPrice: nil, price: 0.0, currency: nil,
            trackViewUrl: "https://apps.apple.com/app/id\(trackId)",
            artworkUrl60: nil, artworkUrl100: nil, artworkUrl512: nil,
            screenshotUrls: nil, ipadScreenshotUrls: nil, description: nil, releaseNotes: nil,
            sellerName: nil, genres: nil, primaryGenreName: nil, contentAdvisoryRating: nil,
            averageUserRating: nil, userRatingCount: nil, fileSizeBytes: nil, minimumOsVersion: nil,
            currentVersionReleaseDate: nil, releaseDate: nil, isGameCenterEnabled: nil,
            supportedDevices: nil, languageCodesISO2A: nil, advisories: nil, features: nil)
    }
    private static func storeRegions(_ accountRegion: String) -> [String] {
        var seen = Set<String>()
        return ([accountRegion, "US", "CN", "HK", "TW", "JP", "GB"])
            .map { $0.uppercased() }
            .filter { seen.insert($0).inserted }
    }
    static func lookupAcrossRegions(bundleId: String, accountRegion: String) async -> iTunesSearchResult? {
        let regions = storeRegions(accountRegion)
        let hits = await withTaskGroup(of: (String, iTunesSearchResult?).self) { group -> [String: iTunesSearchResult] in
            for region in regions {
                group.addTask {
                    let hit = try? await iTunesClient.shared.lookup(bundleIdentifier: bundleId, countryCode: region)
                    return (region, hit)
                }
            }
            var acc: [String: iTunesSearchResult] = [:]
            for await (region, hit) in group {
                if let hit { acc[region] = hit }
            }
            return acc
        }
        for region in regions {
            if let hit = hits[region] { return hit }
        }
        return nil
    }
    static func lookupAcrossRegions(trackId: Int, accountRegion: String) async -> iTunesSearchResult? {
        let regions = storeRegions(accountRegion)
        let hits = await withTaskGroup(of: (String, iTunesSearchResult?).self) { group -> [String: iTunesSearchResult] in
            for region in regions {
                group.addTask {
                    let hit = try? await iTunesClient.shared.lookup(trackId: trackId, countryCode: region)
                    return (region, hit)
                }
            }
            var acc: [String: iTunesSearchResult] = [:]
            for await (region, hit) in group {
                if let hit { acc[region] = hit }
            }
            return acc
        }
        for region in regions {
            if let hit = hits[region] { return hit }
        }
        return nil
    }
    var searchingIndicator: some SwiftUI.View {
        VStack(spacing: 24) {
            ZStack {
                Circle()
                    .stroke(themeManager.accentColor.opacity(0.2), lineWidth: 4)
                    .frame(width: 60, height: 60)
                Circle()
                    .trim(from: 0, to: 0.7)
                    .stroke(
                        LinearGradient(
                            colors: [themeManager.accentColor, Color(.systemGray4)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round)
                    )
                    .frame(width: 60, height: 60)
                    .rotationEffect(.degrees(searching && !reduceMotion ? 360 : 0))
                    .animation(
                        reduceMotion ? nil : .linear(duration: 1.5).repeatForever(autoreverses: false),
                        value: searching
                    )
            }
            VStack(spacing: 8) {
                Text("searching".localized)
                    .font(.app(.title2))
                    .foregroundColor(themeManager.textPrimary)
                Text("finding_best_results".localized)
                    .font(.app(.body))
                    .foregroundColor(themeManager.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
    var emptyStateView: some SwiftUI.View {
        VStack(spacing: 24) {
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)
                .cornerRadius(24)
            VStack(spacing: 8) {
                Text("app_downgrade".localized)
                    .font(.app(size: 20, weight: .semibold))
                    .foregroundColor(themeManager.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            if !searchHistory.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("search_history".localized)
                            .font(.app(.subheadline))
                            .foregroundColor(themeManager.textSecondary)
                        Text("\(searchHistory.count)")
                            .font(.caption2.bold())
                            .foregroundColor(themeManager.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .liquidGlassCapsule()
                        Spacer()
                        Button {
                            withAnimation(AppMotion.quick) {
                                clearSearchHistory()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                Text("clear_all".localized)
                                    .font(.app(.caption))
                            }
                            .foregroundColor(themeManager.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 24)
                    FlowLayout(spacing: 10) {
                        ForEach(searchHistory, id: \.self) { history in
                            HStack(spacing: 6) {
                                Button {
                                    searchKey = history
                                    Task { await performSearch() }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.system(size: 11))
                                            .foregroundColor(themeManager.textSecondary)
                                        Text(history)
                                            .font(.app(.caption))
                                            .foregroundColor(themeManager.textPrimary)
                                            .lineLimit(1)
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, 4)
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PressScaleButtonStyle(scale: 0.95))
                                Button {
                                    IslandGenie.swallow(id: "search-history-\(history)", cornerRadius: 16)
                                    withAnimation(AppMotion.quick) {
                                        removeFromHistory(history)
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.secondary.opacity(0.7))
                                        .padding(6)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressScaleButtonStyle(scale: 0.82))
                            }
                            .liquidGlassCapsule(interactive: false)
                            .islandGenieAnchor("search-history-\(history)", cornerRadius: 16)
                        }
                    }
                    .padding(.horizontal, 24)
                }
            }
            if showSearchSuggestions && !searchSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("search_suggestions".localized)
                            .font(.app(.subheadline))
                            .foregroundColor(themeManager.textSecondary)
                        Spacer()
                        Button {
                            showSearchSuggestions = false
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundColor(themeManager.textSecondary)
                        }
                        .buttonStyle(PressScaleButtonStyle(scale: 0.86))
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(searchSuggestions, id: \.self) { suggestion in
                            Button {
                                searchKey = suggestion
                                showSearchSuggestions = false
                                Task { await performSearch() }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 11))
                                        .foregroundColor(themeManager.textSecondary)
                                    Text(suggestion)
                                        .font(.app(.caption))
                                        .foregroundColor(themeManager.textPrimary)
                                        .lineLimit(1)
                                }
                                .padding(.leading, 12)
                                .padding(.trailing, 12)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(PressScaleButtonStyle(scale: 0.95))
                            .liquidGlassCapsule(interactive: false)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
    }
    func searchErrorView(error: String) -> some SwiftUI.View {
        VStack(spacing: 24) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.red.opacity(0.1), .red.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 120, height: 120)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 48, weight: .light))
                    .foregroundColor(.red.opacity(0.8))
            }
            VStack(spacing: 8) {
                Text("search_error".localized)
                    .font(.app(.title))
                    .foregroundColor(themeManager.textPrimary)
                Text(error)
                    .font(.app(.body))
                    .foregroundColor(themeManager.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            Button {
                searchError = nil
                Task {
                    await performSearch()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 16, weight: .medium))
                    Text("retry".localized)
                        .font(.app(.subheadline))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.blue, .blue.opacity(0.8)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
    }
    func resultCardView(item: iTunesSearchResult) -> some SwiftUI.View {
        AppSearchResultCardView(app: item, onTap: {
            InteractionTiming.perform { loadVersionsForApp(item) }
        }, onGetAction: {
            InteractionTiming.perform { handleDownloadApp(item) }
        }, onPurchase: {
            await purchaseForButton(item)
        }, isDownloading: purchasingTrackId == item.trackId,
           wholeCardTappable: true)
        .environment(themeManager)
    }
    func flag(country: String) -> String {
        let base: UInt32 = 127397
        var s = ""
        for v in country.unicodeScalars {
            if let scalar = UnicodeScalar(base + v.value) {
                s.unicodeScalars.append(scalar)
            }
        }
        return String(s)
    }
    @MainActor
    static let curatedApps: [(keywords: [String], bundleId: String)] = [
        (["forward", "fwrd"], "com.forward.iphone")
    ]
    func fetchCuratedApps(term: String, country: String) async -> [iTunesSearchResult] {
        let normalized = term.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }
        var bids: [String] = []
        for entry in Self.curatedApps where entry.keywords.contains(where: { normalized.contains($0) || normalized.count >= 3 && $0.hasPrefix(normalized) }) {
            bids.append(entry.bundleId)
        }
        guard !bids.isEmpty else { return [] }
        var regions = [country.lowercased()]
        if !regions.contains("us") { regions.append("us") }
        let hits: [(Int, iTunesSearchResult)] = await withTaskGroup(of: (Int, iTunesSearchResult?).self) { group in
            for (index, bid) in bids.enumerated() {
                group.addTask {
                    for region in regions {
                        if let hit = try? await iTunesClient.shared.lookup(bundleIdentifier: bid, countryCode: region) {
                            return (index, hit)
                        }
                    }
                    return (index, nil)
                }
            }
            var collected: [(Int, iTunesSearchResult)] = []
            for await (index, hit) in group {
                if let hit { collected.append((index, hit)) }
            }
            return collected
        }
        var seen = Set<Int>()
        return hits.sorted { $0.0 < $1.0 }.map(\.1).filter { seen.insert($0.trackId).inserted }
    }
    private func prefetchArtwork(for results: [iTunesSearchResult]) {
        var requests: [ImageRequest] = []
        for app in results.prefix(10) {
            if let iconURL = app.artworkUrl100, let url = URL(string: iconURL) {
                requests.append(AppImagePipeline.request(
                    url: url,
                    pointSize: CGSize(width: 64, height: 64),
                    contentMode: .fill
                ))
            }
            if let shot = (app.screenshotUrls ?? app.ipadScreenshotUrls)?.first, let url = URL(string: shot) {
                requests.append(AppImagePipeline.request(
                    url: url,
                    pointSize: CGSize(width: 140, height: 250),
                    contentMode: .fit
                ))
            }
        }
        AppImagePipeline.prefetch(requests)
    }
    private func backfillMissingArtwork() {
        var seen = Set<Int>()
        let targets = (searchResult + legacyResults).filter { result in
            guard result.trackId > 0, seen.insert(result.trackId).inserted else { return false }
            return (result.artworkUrl512 ?? "").isEmpty
                && (result.artworkUrl100 ?? "").isEmpty
                && (result.artworkUrl60 ?? "").isEmpty
        }.prefix(24)
        guard !targets.isEmpty else { return }
        let region = appStore.selectedAccount?.countryCode ?? "US"
        Task { @MainActor in
            for target in targets {
                let id = target.trackId
                guard let hit = await Self.lookupAcrossRegions(trackId: id, accountRegion: region) else { continue }
                let icon = hit.artworkUrl512 ?? hit.artworkUrl100 ?? hit.artworkUrl60
                guard icon != nil, !hit.trackName.isEmpty else { continue }
                let merged = iTunesSearchResult(
                    trackId: id,
                    trackName: hit.trackName.isEmpty ? target.trackName : hit.trackName,
                    artistName: hit.artistName ?? target.artistName,
                    bundleId: hit.bundleId.isEmpty ? target.bundleId : hit.bundleId,
                    version: hit.version.isEmpty ? target.version : hit.version,
                    formattedPrice: hit.formattedPrice ?? target.formattedPrice,
                    price: hit.price ?? target.price,
                    currency: hit.currency ?? target.currency,
                    trackViewUrl: hit.trackViewUrl.isEmpty ? target.trackViewUrl : hit.trackViewUrl,
                    artworkUrl60: hit.artworkUrl60 ?? icon,
                    artworkUrl100: hit.artworkUrl100 ?? icon,
                    artworkUrl512: icon,
                    screenshotUrls: hit.screenshotUrls ?? target.screenshotUrls,
                    ipadScreenshotUrls: hit.ipadScreenshotUrls ?? target.ipadScreenshotUrls,
                    description: hit.description ?? target.description,
                    releaseNotes: hit.releaseNotes ?? target.releaseNotes,
                    sellerName: hit.sellerName ?? target.sellerName,
                    genres: hit.genres ?? target.genres,
                    primaryGenreName: hit.primaryGenreName ?? target.primaryGenreName,
                    contentAdvisoryRating: hit.contentAdvisoryRating ?? target.contentAdvisoryRating,
                    averageUserRating: hit.averageUserRating ?? target.averageUserRating,
                    userRatingCount: hit.userRatingCount ?? target.userRatingCount,
                    fileSizeBytes: hit.fileSizeBytes ?? target.fileSizeBytes,
                    minimumOsVersion: hit.minimumOsVersion ?? target.minimumOsVersion,
                    currentVersionReleaseDate: hit.currentVersionReleaseDate ?? target.currentVersionReleaseDate,
                    releaseDate: hit.releaseDate ?? target.releaseDate,
                    isGameCenterEnabled: hit.isGameCenterEnabled ?? target.isGameCenterEnabled,
                    supportedDevices: hit.supportedDevices ?? target.supportedDevices,
                    languageCodesISO2A: hit.languageCodesISO2A ?? target.languageCodesISO2A,
                    advisories: hit.advisories ?? target.advisories,
                    features: hit.features ?? target.features
                )
                if let idx = searchResult.firstIndex(where: { $0.trackId == id }) {
                    searchResult[idx] = merged
                }
                if let idx = legacyResults.firstIndex(where: { $0.trackId == id }) {
                    legacyResults[idx] = merged
                }
                if let icon {
                    let snapshot = [id: icon]
                    Task.detached { DelistedAppDatabase.updateIcons(snapshot) }
                }
                AppDirectory.shared.record(apps: [merged])
            }
        }
    }
    func clearSearch() {
        searchGeneration += 1
        suggestionsDebounce.cancel()
        searchKey = ""
        searchResult = []
        legacyResults = []
        searchError = nil
        searching = false
        searchSuggestions = []
        showSearchSuggestions = false
    }
    @MainActor
    func performSearch(announce: Bool = true) async {
        let term = searchKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searchGeneration += 1
        let generation = searchGeneration
        scrollTracker.reset()
        if announce { SoundEffects.play(.scan) }
        AnalyticsManager.shared.track("search", properties: ["keyword": term])
        let regionToUse = appStore.selectedAccount?.countryCode ?? "US"
        withAnimation(AppMotion.quick) {
            searching = true
            searchResult = []
            legacyResults = []
            searchError = nil
        }
        addToSearchHistory(term)
        let termKind = Self.classifySearchTerm(term)
        if case .keyword = termKind {} else {
            await performEntitySearch(kind: termKind, region: regionToUse, generation: generation)
            return
        }
        let curatedTask = Task { await fetchCuratedApps(term: term, country: regionToUse) }
        let cacheKey = "\(term)_\(searchType.rawValue)_\(regionToUse)"
        if let cachedResult = SearchResultCache.shared.get(cacheKey) {
            let curatedHits = await curatedTask.value
            let curatedIds = Set(curatedHits.map(\.trackId))
            let merged = curatedHits + cachedResult.filter { !curatedIds.contains($0.trackId) }
            await MainActor.run {
                guard generation == searchGeneration,
                      term == searchKey.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                withAnimation(AppMotion.standard) {
                    searchResult = merged
                    searching = false
                }
                prefetchArtwork(for: merged)
                backfillMissingArtwork()
            }
            guard generation == searchGeneration else { return }
            let excludeIds = Set(cachedResult.map(\.bundleId))
            Task { @MainActor in
                let hits = await fetchLegacyApps(term: term, exclude: excludeIds)
                if generation == searchGeneration,
                   term == searchKey.trimmingCharacters(in: .whitespacesAndNewlines) {
                    withAnimation(AppMotion.standard) {
                        legacyResults = hits
                    }
                    backfillMissingArtwork()
                }
            }
            return
        }
        do {
            let response = try await iTunesClient.shared.search(
                term: term,
                limit: pageSize,
                countryCode: regionToUse,
                deviceFamily: searchType
            )
            var finalResults = response ?? []
            if finalResults.isEmpty, term.contains("."), case .some(let hit) = try? await iTunesClient.shared.lookup(bundleIdentifier: term, countryCode: regionToUse) {
                finalResults = [hit]
            }
            let firstBatch = finalResults
            await MainActor.run {
                guard generation == searchGeneration else { return }
                withAnimation(AppMotion.standard) {
                    searchResult = firstBatch
                    searching = false
                    SearchResultCache.shared.set(firstBatch, for: cacheKey)
                    updateSearchSuggestions(from: firstBatch)
                    AppDirectory.shared.record(apps: firstBatch)
                }
                prefetchArtwork(for: firstBatch)
                backfillMissingArtwork()
            }
            guard generation == searchGeneration else {
                curatedTask.cancel()
                return
            }
            Task { @MainActor in
                let curatedHits = await curatedTask.value
                guard generation == searchGeneration, !curatedHits.isEmpty,
                      term == searchKey.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                let curatedIds = Set(curatedHits.map(\.trackId))
                let merged = curatedHits + searchResult.filter { !curatedIds.contains($0.trackId) }
                withAnimation(AppMotion.standard) {
                    searchResult = merged
                    SearchResultCache.shared.set(merged, for: cacheKey)
                }
                backfillMissingArtwork()
            }
            let excludeIds = Set(finalResults.map(\.bundleId))
            Task { @MainActor in
                let hits = await fetchLegacyApps(term: term, exclude: excludeIds)
                if generation == searchGeneration,
                   term == searchKey.trimmingCharacters(in: .whitespacesAndNewlines) {
                    withAnimation(AppMotion.standard) {
                        legacyResults = hits
                    }
                    backfillMissingArtwork()
                }
            }
        } catch {
            curatedTask.cancel()
            let hits = await fetchLegacyApps(term: term, exclude: [])
            await MainActor.run {
                guard generation == searchGeneration else { return }
                withAnimation(AppMotion.quick) {
                    searching = false
                    if hits.isEmpty {
                        searchError = error.localizedDescription
                    } else {
                        searchError = nil
                        legacyResults = hits
                    }
                }
                if !hits.isEmpty {
                    backfillMissingArtwork()
                }
            }
        }
    }
    enum SearchTermKind {
        case trackId(Int)
        case bundleId(String)
        case keyword(String)
    }
    static func classifySearchTerm(_ raw: String) -> SearchTermKind {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = extractTrackId(term) { return .trackId(id) }
        if isBundleId(term) { return .bundleId(term) }
        return .keyword(term)
    }
    private static func extractTrackId(_ term: String) -> Int? {
        let lower = term.lowercased()
        if let regex = try? NSRegularExpression(pattern: "(?:^|[^a-z0-9])id[=:/]?(\\d{4,})(?:[^a-z0-9]|$)") {
            let range = NSRange(lower.startIndex..., in: lower)
            if let match = regex.firstMatch(in: lower, range: range),
               let digitsRange = Range(match.range(at: 1), in: lower),
               let value = Int(lower[digitsRange]) {
                return value
            }
        }
        if lower.allSatisfy(\.isNumber), let value = Int(lower), value > 0 {
            return value
        }
        return nil
    }
    private static func isBundleId(_ term: String) -> Bool {
        guard term.contains("."), !term.contains(" "),
              !term.hasPrefix("."), !term.hasSuffix(".") else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
        return term.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
    @MainActor
    private func performEntitySearch(kind: SearchTermKind, region: String, generation: Int) async {
        let cacheKey: String
        switch kind {
        case .trackId(let id):
            cacheKey = "id_\(id)_\(region.lowercased())"
        case .bundleId(let bid):
            cacheKey = "bid_\(bid.lowercased())_\(region.lowercased())"
        case .keyword:
            return
        }
        if let cached = SearchResultCache.shared.get(cacheKey), let hit = cached.first {
            withAnimation(AppMotion.standard) {
                searchResult = [hit]
                searching = false
            }
            prefetchArtwork(for: [hit])
            if (hit.artworkUrl512 ?? hit.artworkUrl100 ?? hit.artworkUrl60 ?? "").isEmpty, hit.trackId > 0 {
                backfillMissingArtwork()
            }
            return
        }
        var hit: iTunesSearchResult?
        switch kind {
        case .trackId(let id):
            hit = await Self.lookupAcrossRegions(trackId: id, accountRegion: region)
            if hit == nil {
                let enriched = await Self.resolveDelistedApp(Self.placeholderResult(trackId: id))
                if !enriched.trackName.isEmpty { hit = enriched }
            }
        case .bundleId(let bid):
            hit = await Self.lookupAcrossRegions(bundleId: bid, accountRegion: region)
            if hit == nil,
               let entry = AppDirectory.shared.entry(forBundleId: bid),
               let legacy = Self.legacyResult(from: entry) {
                hit = legacy
            }
        case .keyword:
            return
        }
        if let hit {
            let hasArtwork = !(hit.artworkUrl512 ?? hit.artworkUrl100 ?? hit.artworkUrl60 ?? "").isEmpty
            if hasArtwork {
                SearchResultCache.shared.set([hit], for: cacheKey)
                AppDirectory.shared.record(apps: [hit])
            }
        }
        guard generation == searchGeneration else { return }
        withAnimation(AppMotion.standard) {
            if let hit {
                searchResult = [hit]
                searchError = nil
            } else {
                searchError = "api_err_app_not_found".localized
            }
            searching = false
        }
        if let hit { prefetchArtwork(for: [hit]) }
    }
    func updateSearchSuggestions(from results: [iTunesSearchResult]) {
        let suggestions = results.compactMap { result -> String? in
            let name = result.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        guard !suggestions.isEmpty else { return }
        let key = searchKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        let combined = Array(Set(suggestions))
        searchSuggestionsCache.setValue(combined, forKey: key)
        if searchKeyFocused {
            searchSuggestions = Array(Set((searchSuggestions + combined))).sorted()
        }
    }
    func loadSearchHistory() {
        if let data = try? JSONDecoder().decode([String].self, from: searchHistoryData) {
            searchHistory = data
        }
    }
    func saveSearchHistory() {
        if let data = try? JSONEncoder().encode(searchHistory) {
            searchHistoryData = data
        }
    }
    func addToSearchHistory(_ query: String) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return }
        searchHistory.removeAll { $0 == trimmedQuery }
        searchHistory.insert(trimmedQuery, at: 0)
        if searchHistory.count > 50 {
            searchHistory = Array(searchHistory.prefix(50))
        }
        saveSearchHistory()
    }
    func removeFromHistory(_ query: String) {
        searchHistory.removeAll { $0 == query }
        saveSearchHistory()
    }
    func clearSearchHistory() {
        searchHistory.removeAll()
        saveSearchHistory()
    }
    func fetchRemoteSuggestions(for query: String) async {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if isFetchingSuggestions { return }
        isFetchingSuggestions = true
        defer { isFetchingSuggestions = false }
        if let cached = searchSuggestionsCache.value(forKey: query) {
            let combined = Array(Set((searchSuggestions + cached))).sorted()
            await MainActor.run { self.searchSuggestions = combined }
            return
        }
        let res = await SearchManager.shared.suggest(term: query)
        switch res {
        case .success(let terms):
            let remote = terms.map { $0.term }
            searchSuggestionsCache.setValue(remote, forKey: query)
            let combined = Array(Set((searchSuggestions + remote))).sorted()
            await MainActor.run { self.searchSuggestions = combined }
        case .failure:
            break
        }
    }
    func getSearchSuggestions(for query: String) -> [String] {
        guard !query.isEmpty else { return [] }
        let lowercaseQuery = query.lowercased()
        let historySuggestions = searchHistory.filter { $0.lowercased().contains(lowercaseQuery) }
        let dynamicSuggestions = searchSuggestions.filter { $0.lowercased().contains(lowercaseQuery) }
        return Array(Set(historySuggestions + dynamicSuggestions)).prefix(5).map { $0 }
    }
    private func openAppStorePage(for item: iTunesSearchResult) {
        let urlStr = item.trackViewUrl
        guard let url = URL(string: urlStr) else { return }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #elseif os(iOS)
        UIApplication.shared.open(url)
        #endif
    }
    @MainActor
    func loadVersionsForApp(_ app: iTunesSearchResult, allowRetry: Bool = true) {
        versionsLoadGeneration += 1
        let generation = versionsLoadGeneration
        let isRetry = !allowRetry
        selectedApp = app
        versionError = nil
        if !isRetry {
            availableVersions = []
        }
        isLoadingVersions = true
        showVersionPicker = true
        if !isRetry, app.trackId > 0, var cached = VersionListCache.shared.get(app.trackId) {
            cached.normalizeVersionOrder()
            availableVersions = cached
            isLoadingVersions = false
        }
        Task {
            let accountCountry = self.appStore.selectedAccount?.countryCode
                ?? Locale.current.region?.identifier
                ?? "US"
            var targetApp = app
            if targetApp.trackId <= 0, !targetApp.bundleId.isEmpty {
                if let hit = await Self.lookupAcrossRegions(bundleId: targetApp.bundleId, accountRegion: accountCountry) {
                    targetApp = hit
                    await MainActor.run {
                        if self.versionsLoadGeneration == generation,
                           self.selectedApp?.bundleId == app.bundleId {
                            self.selectedApp = hit
                        }
                    }
                }
            }
            let trackId = targetApp.trackId
            do {
                guard trackId > 0 else {
                    throw NSError(domain: "SearchView", code: -2, userInfo: [NSLocalizedDescriptionKey: "api_err_app_not_found".localized])
                }
                let accountCopy = appStore.selectedAccount
                let qimaiTask = Task { () -> [String: QimaiVersionRecord] in
                    await QimaiVersionNotes.records(appID: String(trackId), preferredCountries: [accountCountry, "cn", "us"])
                }
                let proTask = Task { (try? await withTimeout(seconds: 20, operation: {
                    await fetchProIDHistory(trackId: trackId)
                })) ?? [] }
                let storeTask: Task<Result<[StoreAppVersion], StoreError>?, Never>? = {
                    guard let accountCopy else { return nil }
                    return Task { try? await withTimeout(seconds: 15, operation: {
                        await StoreClient.shared.getAppVersions(
                            trackId: String(trackId),
                            account: accountCopy,
                            countryCode: accountCountry
                        )
                    }) }
                }()
                let primaryCountries = accountCountry.uppercased() == "US" ? ["US"] : [accountCountry, "US"]
                let histTask = Task { () -> [iTunesClient.AppVersionInfo] in
                    for cc in primaryCountries {
                        if let r = try? await withTimeout(seconds: 10, operation: {
                            try await iTunesClient.shared.versionHistory(id: trackId, country: cc)
                        }), !r.isEmpty { return r }
                    }
                    return []
                }
                let proVersions = await proTask.value
                if !proVersions.isEmpty {
                    var quick = proVersions.map { pv in
                        StoreAppVersion(versionString: pv.version, versionId: pv.versionId,
                                        isCurrent: false, releaseDate: pv.releaseDate, releaseNotes: nil, fileSize: pv.fileSize)
                    }
                    quick.normalizeVersionOrder()
                    await MainActor.run {
                        guard self.versionsLoadGeneration == generation, self.selectedApp?.trackId == trackId else { return }
                        if self.availableVersions.isEmpty {
                            self.availableVersions = quick
                            self.versionError = nil
                            self.isLoadingVersions = false
                        }
                    }
                }
                var storeVersionsResult: Result<[StoreAppVersion], StoreError>? = nil
                if let storeTask { storeVersionsResult = await storeTask.value }
                let hist = await histTask.value
                let storeSummary: String
                switch storeVersionsResult {
                case .none: storeSummary = "none"
                case .success(let vs)?: storeSummary = "ok(\(vs.count))"
                case .failure(let err)?: storeSummary = "fail(\(err.localizedDescription))"
                }
                DiagnosticsLog.log("versions tid=\(trackId) pro=\(proVersions.count) store=\(storeSummary) hist=\(hist.count) retry=\(allowRetry)")
                if let result = storeVersionsResult, case .success(let versions) = result, !versions.isEmpty {
                    await MainActor.run {
                        guard self.versionsLoadGeneration == generation, self.selectedApp?.trackId == trackId else { return }
                        var mergedVersions = versions
                        var versionInfoMap: [String: (releaseDate: Date?, releaseNotes: String?)] = [:]
                        for h in hist {
                            versionInfoMap[h.version] = (h.releaseDate, h.releaseNotes)
                        }
                        var sizeByVersion: [String: Int64] = [:]
                        var sizeById: [String: Int64] = [:]
                        for pv in proVersions {
                            guard let size = pv.fileSize else { continue }
                            if sizeByVersion[pv.version] == nil { sizeByVersion[pv.version] = size }
                            if sizeById[pv.versionId] == nil { sizeById[pv.versionId] = size }
                        }
                        var histCursor = 0
                        for i in 0..<mergedVersions.count {
                            let v = mergedVersions[i]
                            let verStr = v.versionString
                            if v.versionString.isEmpty {
                                if histCursor < hist.count {
                                    mergedVersions[i].versionString = hist[histCursor].version
                                    if v.releaseDate == nil {
                                        mergedVersions[i].releaseDate = hist[histCursor].releaseDate
                                    }
                                    mergedVersions[i].releaseNotes = hist[histCursor].releaseNotes
                                    histCursor += 1
                                }
                            } else if let info = versionInfoMap[verStr] {
                                if v.releaseDate == nil {
                                    mergedVersions[i].releaseDate = info.releaseDate
                                }
                                if (v.releaseNotes == nil || v.releaseNotes!.isEmpty) && info.releaseNotes != nil && !info.releaseNotes!.isEmpty {
                                    mergedVersions[i].releaseNotes = info.releaseNotes
                                }
                            }
                        }
                        let incomingNames = Set(proVersions.map { $0.version })
                        var merged = mergedVersions.filter { !incomingNames.contains($0.versionString) }
                        var notesByVersion: [String: (releaseDate: Date?, releaseNotes: String?)] = versionInfoMap
                        for v in mergedVersions where !v.versionString.isEmpty {
                            let existing = notesByVersion[v.versionString]
                            notesByVersion[v.versionString] = (
                                releaseDate: existing?.releaseDate ?? v.releaseDate,
                                releaseNotes: v.releaseNotes ?? existing?.releaseNotes
                            )
                        }
                        for pv in proVersions {
                            let info = notesByVersion[pv.version]
                            merged.append(StoreAppVersion(
                                versionString: pv.version,
                                versionId: pv.versionId,
                                isCurrent: false,
                                releaseDate: pv.releaseDate ?? info?.releaseDate,
                                releaseNotes: info?.releaseNotes,
                                fileSize: pv.fileSize
                            ))
                        }
                        merged.normalizeVersionOrder()
                        let known = Set(merged.map { $0.versionString })
                        for info in hist where !known.contains(info.version) {
                            merged.append(StoreAppVersion(
                                versionString: info.version,
                                versionId: "",
                                isCurrent: false,
                                releaseDate: info.releaseDate,
                                releaseNotes: info.releaseNotes
                            ))
                        }
                        for index in merged.indices where merged[index].fileSize == nil {
                            merged[index].fileSize = sizeByVersion[merged[index].versionString] ?? sizeById[merged[index].versionId]
                        }
                        merged.normalizeVersionOrder()
                        self.availableVersions = merged
                        self.versionHistory = hist.sorted { $0.releaseDate > $1.releaseDate }
                        self.versionError = nil
                        self.isLoadingVersions = false
                        VersionListCache.shared.set(merged, for: trackId)
                    }
                } else if !hist.isEmpty {
                    var fallbackVersions = hist.map { info in
                        StoreAppVersion(
                            versionString: info.version,
                            versionId: "",
                            isCurrent: false,
                            releaseDate: info.releaseDate,
                            releaseNotes: info.releaseNotes
                        )
                    }
                    fallbackVersions.normalizeVersionOrder()
                    await MainActor.run {
                        guard self.versionsLoadGeneration == generation, self.selectedApp?.trackId == trackId else { return }
                        self.availableVersions = fallbackVersions
                        self.versionHistory = hist.sorted { $0.releaseDate > $1.releaseDate }
                        self.versionError = nil
                        self.isLoadingVersions = false
                        VersionListCache.shared.set(fallbackVersions, for: trackId)
                    }
                } else {
                    var resolvedApp = targetApp
                    if resolvedApp.version.isEmpty, resolvedApp.bundleId.isEmpty {
                        resolvedApp = await Self.resolveDelistedApp(resolvedApp)
                    }
                    var fallbackVersions: [StoreAppVersion] = []
                    for pv in proVersions {
                        fallbackVersions.append(StoreAppVersion(
                            versionString: pv.version,
                            versionId: pv.versionId,
                            isCurrent: false,
                            releaseDate: pv.releaseDate,
                            releaseNotes: nil,
                            fileSize: pv.fileSize
                        ))
                    }
                    let fromPro = !fallbackVersions.isEmpty
                    if fallbackVersions.isEmpty, !resolvedApp.version.isEmpty {
                        fallbackVersions = [StoreAppVersion(
                            versionString: resolvedApp.version,
                            versionId: "",
                            isCurrent: true
                        )]
                    }
                    guard !fallbackVersions.isEmpty else {
                        throw NSError(domain: "SearchView", code: -1, userInfo: [NSLocalizedDescriptionKey: "versions_unavailable".localized])
                    }
                    fallbackVersions.normalizeVersionOrder()
                    let resolved = fallbackVersions
                    let keepLoading = resolved.count <= 1 && allowRetry
                    await MainActor.run {
                        guard self.versionsLoadGeneration == generation, self.selectedApp?.trackId == trackId else { return }
                        self.selectedApp = resolvedApp
                        self.availableVersions = resolved
                        self.versionError = nil
                        self.isLoadingVersions = keepLoading
                        if fromPro, resolved.count > 1 {
                            VersionListCache.shared.set(resolved, for: trackId)
                        }
                    }
                    if allowRetry && !fromPro {
                        scheduleVersionRetry(for: app, generation: generation)
                    }
                }
                let qimaiRecords = await qimaiTask.value
                await applyQimaiNotes(trackId: trackId, records: qimaiRecords, generation: generation)
                if let accountCopy, self.versionsLoadGeneration == generation, self.selectedApp?.trackId == trackId {
                    await applyAppleVersions(trackId: trackId, account: accountCopy, generation: generation)
                }
            } catch {
                DiagnosticsLog.log("versions catch tid=\(trackId) gen=\(generation) retry=\(allowRetry) err=\(error.localizedDescription)")
                guard self.versionsLoadGeneration == generation else { return }
                if allowRetry {
                    scheduleVersionRetry(for: app, generation: generation)
                }
                await MainActor.run {
                    guard self.versionsLoadGeneration == generation, self.selectedApp?.trackId == trackId else { return }
                    if !self.availableVersions.isEmpty {
                        self.isLoadingVersions = false
                    } else if !app.version.isEmpty {
                        self.availableVersions = [StoreAppVersion(
                            versionString: app.version,
                            versionId: "",
                            isCurrent: true
                        )]
                        self.versionError = nil
                        self.isLoadingVersions = allowRetry
                    } else if allowRetry {
                        self.isLoadingVersions = true
                    } else {
                        self.versionError = error.localizedDescription
                        self.isLoadingVersions = false
                    }
                }
            }
        }
    }
    @MainActor
    private func applyAppleVersions(trackId: Int, account: Account, generation: Int) async {
        let app = String(trackId)
        var ids = AppleVersionCatalog.shared.ids(app: app)
        if let fresh = try? await withTimeout(seconds: 20, operation: {
            try await StoreRequest.shared.versionIdentifiers(appIdentifier: app, account: account)
        }), !fresh.ids.isEmpty {
            ids = fresh.ids
            AppleVersionCatalog.shared.setIds(app: app, ids: fresh.ids, latestId: fresh.latestId)
        }
        guard !ids.isEmpty, self.versionsLoadGeneration == generation else { return }
        let knownIds = Set(availableVersions.map { $0.versionId })
        let knownNames = Set(availableVersions.map { $0.versionString })
        var additions: [StoreAppVersion] = []
        for id in ids where !knownIds.contains(id) {
            let resolved = AppleVersionCatalog.shared.resolved(app: app, id: id)
            if let version = resolved?.version, !version.isEmpty, knownNames.contains(version) { continue }
            additions.append(StoreAppVersion(
                versionString: resolved?.version ?? "", versionId: id, isCurrent: false,
                releaseDate: nil, releaseNotes: nil, fileSize: resolved?.fileSize
            ))
        }
        DiagnosticsLog.log("apple versions tid=\(trackId) ids=\(ids.count) known=\(knownIds.count) additions=\(additions.count)")
        guard !additions.isEmpty else { return }
        availableVersions.append(contentsOf: additions)
        availableVersions.normalizeVersionOrder()
        VersionListCache.shared.set(availableVersions, for: trackId)
        await resolveAppleVersions(trackId: trackId, account: account, generation: generation,
                                   ids: additions.map { $0.versionId })
    }

    @MainActor
    private func applyQimaiNotes(trackId: Int, records: [String: QimaiVersionRecord], generation: Int) async {
        guard self.versionsLoadGeneration == generation, self.selectedApp?.trackId == trackId, !records.isEmpty else { return }
        let normalized = Dictionary(records.map { (QimaiVersionCatalog.normalizedVersion($0.key), $0.value) }) { first, _ in first }
        var applied = 0
        for index in availableVersions.indices {
            let version = availableVersions[index].versionString
            guard let record = records[version] ?? normalized[QimaiVersionCatalog.normalizedVersion(version)] else { continue }
            if (availableVersions[index].releaseNotes ?? "").isEmpty, !record.note.isEmpty {
                availableVersions[index].releaseNotes = record.note
                applied += 1
            }
            if availableVersions[index].releaseDate == nil, let date = record.releaseDate {
                availableVersions[index].releaseDate = date
            }
        }
        DiagnosticsLog.log("qimai notes tid=\(trackId) versions=\(records.count) applied=\(applied) total=\(availableVersions.count)")
        VersionListCache.shared.set(availableVersions, for: trackId)
    }

    @MainActor
    private func resolveAppleVersions(trackId: Int, account: Account, generation: Int, ids: [String]) async {
        let app = String(trackId)
        let pending = ids.filter { id in
            guard let resolved = AppleVersionCatalog.shared.resolved(app: app, id: id) else { return true }
            if let failedAt = resolved.failedAt,
               Date().timeIntervalSince(failedAt) < AppleVersionCatalog.failureRetryInterval { return false }
            return resolved.version.isEmpty || resolved.fileSize == nil
        }
        guard !pending.isEmpty else { return }
        let half = (pending.count + 1) / 2
        async let first: Void = resolveAppleChunk(Array(pending[..<half]), trackId: trackId, account: account, generation: generation)
        async let second: Void = resolveAppleChunk(Array(pending[half...]), trackId: trackId, account: account, generation: generation)
        _ = await (first, second)
        guard self.versionsLoadGeneration == generation else { return }
        availableVersions.normalizeVersionOrder()
        VersionListCache.shared.set(availableVersions, for: trackId)
    }

    @MainActor
    private func resolveAppleChunk(_ ids: [String], trackId: Int, account: Account, generation: Int) async {
        let app = String(trackId)
        var logged = 0
        for id in ids {
            guard self.versionsLoadGeneration == generation, self.showVersionPicker else { return }
            guard let result = try? await StoreRequest.shared.versionMetadata(appIdentifier: app, versionId: id, account: account),
                  !result.version.isEmpty else {
                AppleVersionCatalog.shared.setFailed(app: app, id: id)
                continue
            }
            AppleVersionCatalog.shared.setResolved(app: app, id: id, version: result.version, releaseDate: nil, fileSize: result.fileSize)
            if logged < 3 {
                logged += 1
                DiagnosticsLog.log("apple version tid=\(trackId) id=\(id) v=\(result.version) date=\(result.releaseDate.map { String(Int($0.timeIntervalSince1970)) } ?? "nil")")
            }
            guard self.versionsLoadGeneration == generation else { return }
            if let index = availableVersions.firstIndex(where: { $0.versionString == result.version && $0.versionId.isEmpty }) {
                let existing = availableVersions[index]
                let qimai = QimaiVersionCatalog.shared.record(app: app, version: result.version)
                let notes = (existing.releaseNotes ?? "").isEmpty ? qimai?.note : existing.releaseNotes
                availableVersions[index] = StoreAppVersion(
                    versionString: existing.versionString, versionId: id, isCurrent: existing.isCurrent,
                    releaseDate: existing.releaseDate ?? qimai?.releaseDate, releaseNotes: notes,
                    fileSize: existing.fileSize ?? result.fileSize
                )
                availableVersions.removeAll { $0.versionId == id && $0.versionString.isEmpty }
            } else if let index = availableVersions.firstIndex(where: { $0.versionId == id && $0.versionString.isEmpty }) {
                availableVersions[index].versionString = result.version
                let qimai = QimaiVersionCatalog.shared.record(app: app, version: result.version)
                if availableVersions[index].releaseDate == nil {
                    availableVersions[index].releaseDate = qimai?.releaseDate
                }
                if (availableVersions[index].releaseNotes ?? "").isEmpty {
                    availableVersions[index].releaseNotes = qimai?.note
                }
                if availableVersions[index].fileSize == nil {
                    availableVersions[index].fileSize = result.fileSize
                }
            }
        }
    }

    @MainActor
    private func scheduleVersionRetry(for app: iTunesSearchResult, generation: Int? = nil) {
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard self.selectedApp?.trackId == app.trackId else { return }
            if let generation, self.versionsLoadGeneration != generation { return }
            guard self.availableVersions.count <= 1 else { return }
            self.loadVersionsForApp(app, allowRetry: false)
        }
    }
    var versionPickerSheet: some SwiftUI.View {
        ZStack {
            LiquidGlassBackdrop()
                .environment(themeManager)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button("back".localized) {
                        showVersionPicker = false
                    }
                    .foregroundColor(themeManager.accentForeground)
                    .font(.app(size: 16, weight: .medium))
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 10)
                VStack(spacing: 0) {
                    versionPickerAccountIndicator
                        .padding(.top, 10)
                    if isLoadingVersions {
                        loadingVersionsView
                    } else if let error = versionError {
                        AnyView(errorView(error: error))
                    } else if availableVersions.isEmpty {
                        let _ = DiagnosticsLog.log("versions empty fallback tid=\(selectedApp?.trackId ?? 0) loading=\(isLoadingVersions) err=\(versionError ?? "nil")")
                        AnyView(errorView(error: "versions_unavailable_retry".localized))
                    } else {
                        versionsListView
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous))
                .themedGlassCard(cornerRadius: AppCorner.r(20))
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .onAppear {
            if !isLoadingVersions, versionError == nil, availableVersions.isEmpty, let app = selectedApp {
                DiagnosticsLog.log("versions dead-end onAppear tid=\(app.trackId) gen=\(versionsLoadGeneration) ver=\(app.version) bundle=\(app.bundleId)")
                loadVersionsForApp(app, allowRetry: false)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
    var loadingVersionsView: some SwiftUI.View {
        VStack(spacing: 24) {
            ProgressView()
                .scaleEffect(1.2)
            Text("loading_versions".localized)
                .font(.app(.body))
                .foregroundColor(themeManager.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    func errorView(error: String) -> some SwiftUI.View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundColor(ThemeManager.shared.statusDanger)
            Text("load_failed".localized)
                .font(.app(size: 22, weight: .semibold))
            Text(error)
                .font(.app(.body))
                .foregroundColor(themeManager.textSecondary)
                .multilineTextAlignment(.center)
            Button("retry".localized) {
                if let app = selectedApp {
                    loadVersionsForApp(app, allowRetry: false)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var versionsListView: some SwiftUI.View {
        ScrollView {
            LazyVStack(spacing: 16) {
                VStack(spacing: 16) {
                    ResourceImage(
                        url: URL(string: selectedApp?.artworkUrl512 ?? ""),
                        pointSize: CGSize(width: 100, height: 100),
                        contentMode: .fit,
                        cornerRadius: AppCorner.r(20)
                    )
                    .frame(width: 100, height: 100)
                    .liquidGlassSurface(cornerRadius: AppCorner.r(20), clear: true, live: true, interactive: false)
                    VStack(spacing: 8) {
                        Text(selectedApp?.trackName ?? "APP")
                            .font(.app(size: 28, weight: .bold))
                            .foregroundColor(themeManager.textPrimary)
                            .multilineTextAlignment(.center)
                        Text(selectedApp?.artistName ?? "Unknown Developer")
                            .font(.app(.body))
                            .foregroundColor(themeManager.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                HStack {
                    Text("version_history".localized)
                        .font(.app(size: 22, weight: .bold))
                        .foregroundColor(themeManager.textPrimary)
                    Spacer()
                    Text(String(format: "x_versions".localized, String(availableVersions.count)))
                        .font(.app(.caption2))
                        .foregroundColor(themeManager.textSecondary)
                        .animation(.snappy, value: availableVersions.count)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(themeManager.accentColor.opacity(0.1))
                        )
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                ForEach(availableVersions, id: \.id) {
                    createModernVersionRow(version: $0)
                }
            }
            .padding(.bottom, 24)
        }
    }
    private func createModernVersionRow(version: StoreAppVersion) -> some SwiftUI.View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(version.versionString.isEmpty ? "#\(version.versionId)" : getVersionNumber(version: version))
                            .font(.app(size: 17, weight: .bold))
                            .foregroundColor(themeManager.accentForeground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(themeManager.accentColor.opacity(0.1))
                            )
                        if let date = getVersionDate(version: version) {
                            Text(date)
                                .font(.app(size: 17, weight: .bold))
                                .foregroundColor(themeManager.accentForeground)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(themeManager.accentColor.opacity(0.1))
                                )
                        }
                    }
                }
                Spacer()
                Button(action: {
                    Task {
                        if let app = selectedApp {
                            await downloadVersion(app: app, version: version)
                        }
                    }
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.app(.caption))
                        Text("download".localized)
                            .font(.app(size: 11, weight: .medium))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        LinearGradient(
                            colors: [themeManager.accentColor, themeManager.accentColor.opacity(0.8)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(PlainButtonStyle())
            }
            if (!version.versionId.isEmpty && !version.versionString.isEmpty) || version.formattedFileSize != nil {
                HStack(spacing: 14) {
                    if !version.versionId.isEmpty, !version.versionString.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "number.circle.fill")
                                .font(.app(.caption2))
                            Text("ID: \(version.versionId)")
                                .font(.app(.caption))
                                .lineLimit(1)
                        }
                        .foregroundColor(themeManager.textSecondary)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    if let sizeText = version.formattedFileSize {
                        HStack(spacing: 6) {
                            Image(systemName: "internaldrive.fill")
                                .font(.app(.caption2))
                            Text(String(format: "file_size_x".localized, sizeText))
                                .font(.app(.caption))
                                .lineLimit(1)
                        }
                        .foregroundColor(themeManager.textSecondary)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            if let notes = version.releaseNotes, !notes.isEmpty {
                VersionNotesSection(notes: notes, isExpanded: expandedNotes.contains(version.id)) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if expandedNotes.contains(version.id) {
                            expandedNotes.remove(version.id)
                        } else {
                            expandedNotes.insert(version.id)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(16))
                .fill(themeManager.fillTertiary)
                .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
        )
        .padding(.horizontal, 24)
    }
    private func getVersionNumber(version: StoreAppVersion) -> String {
        return String(format: "version_x".localized, version.versionString)
    }
    private func getVersionDate(version: StoreAppVersion) -> String? {
        let versionStr = version.versionString
        if let date = version.formattedReleaseDate {
            return date
        }
        if let h = versionHistory.first(where: { $0.version == versionStr }) {
            return h.formattedDate
        }
        return nil
    }
    @MainActor
    func downloadVersion(app: iTunesSearchResult, version: StoreAppVersion) async {
        showVersionPicker = false
        guard appStore.selectedAccount != nil else {
            purchaseAlertText = "session_err_no_account".localized
            showPurchaseAlert = true
            return
        }
        var resolvedApp = app
        if resolvedApp.bundleId.isEmpty, resolvedApp.trackId > 0 {
            resolvedApp = await Self.resolveDelistedApp(resolvedApp)
            selectedApp = resolvedApp
        }
        let appId = resolvedApp.trackId
        guard appId > 0 else {
            purchaseAlertText = "api_err_app_not_found".localized
            showPurchaseAlert = true
            return
        }
        let downloadId = UnifiedDownloadManager.shared.addDownload(
            bundleIdentifier: resolvedApp.bundleId,
            name: resolvedApp.trackName,
            version: version.versionString,
            identifier: appId,
            iconURL: resolvedApp.artworkUrl512,
            versionId: version.versionId,
            price: resolvedApp.price,
            currency: resolvedApp.currency
        )
        if let request = UnifiedDownloadManager.shared.downloadRequests.first(where: { $0.id == downloadId }) {
            SoundEffects.play(.charge)
            UnifiedDownloadManager.shared.startDownload(for: request)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                TabRouter.shared.select(.downloads)
            }
        } else {
        }
    }
    private var currentAccountIndicator: some SwiftUI.View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let account = appStore.selectedAccount {
                    Text("current_account".localized)
                        .font(.app(.caption2))
                        .foregroundColor(themeManager.textSecondary)
                    HStack(spacing: 8) {
                        Text(account.email)
                            .font(.app(size: 12, weight: .medium))
                            .foregroundColor(themeManager.textPrimary)
                        Text(flag(country: account.countryCode))
                            .font(.app(.caption))
                        Text(RegionNames.localizedName(for: account.countryCode))
                            .font(.app(.caption2))
                            .foregroundColor(themeManager.textSecondary)
                    }
                } else {
                    Image(systemName: "person.circle")
                        .font(.app(.caption))
                        .foregroundColor(themeManager.textSecondary)
                }
            }
            Spacer()
            if appStore.hasMultipleAccounts {
                Button("switch_account".localized) {
                    showAccountSheet = true
                }
                .font(.app(.caption))
                .foregroundColor(themeManager.accentForeground)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(themeManager.accentColor.opacity(0.1))
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
    private var versionPickerAccountIndicator: some SwiftUI.View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let account = appStore.selectedAccount {
                    Text("use_account".localized)
                        .font(.app(.caption2))
                        .foregroundColor(themeManager.textSecondary)
                    HStack(spacing: 6) {
                        Text(account.email)
                            .font(.app(size: 12, weight: .medium))
                            .foregroundColor(themeManager.textPrimary)
                            .lineLimit(1)
                        Text(flag(country: account.countryCode))
                            .font(.app(.caption2))
                        Text(RegionNames.localizedName(for: account.countryCode))
                            .font(.app(.caption2))
                            .foregroundColor(themeManager.textSecondary)
                    }
                } else {
                    Image(systemName: "person.circle")
                        .font(.app(.caption))
                        .foregroundColor(themeManager.textSecondary)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .liquidGlassSurface(cornerRadius: 8, clear: true, live: true, floating: false)
        .padding(.horizontal, 16)
    }
    @MainActor
    private func purchaseForButton(_ app: iTunesSearchResult) async -> Bool {
        loadVersionsForApp(app)
        guard let account = appStore.selectedAccount else { return false }
        if purchasedTrackIds.contains(app.trackId) { return true }
        guard purchasingTrackId == nil else { return false }
        purchasingTrackId = app.trackId
        defer { purchasingTrackId = nil }
        do {
            if (app.price ?? 0) == 0 {
                _ = try await withTimeout(seconds: 50, operation: { @Sendable in
                    await PurchaseManager.shared.purchaseAppIfNeeded(
                        appIdentifier: String(app.trackId),
                        account: account,
                        countryCode: account.countryCode,
                        isFree: true
                    )
                })
            } else {
                let check = await PurchaseManager.shared.checkAppOwnership(
                    appIdentifier: String(app.trackId),
                    account: account,
                    countryCode: account.countryCode
                )
                if case .success(true) = check {
                    purchasedTrackIds.insert(app.trackId)
                    return true
                }
            }
            purchasedTrackIds.insert(app.trackId)
            return true
        } catch is SearchTimeoutError {
            let owned = await quickOwnershipCheck(app, account: account)
            if owned {
                purchasedTrackIds.insert(app.trackId)
            }
            return owned
        } catch {
            return false
        }
    }
    @MainActor
    private func handleDownloadApp(_ app: iTunesSearchResult) {
        loadVersionsForApp(app)
        guard let account = appStore.selectedAccount else {
            ToastCenter.shared.warning("session_err_no_account".localized)
            return
        }
        if purchasedTrackIds.contains(app.trackId) { return }
        guard purchasingTrackId == nil else {
            ToastCenter.shared.warning("download_processing".localized)
            return
        }
        Task {
            await MainActor.run { purchasingTrackId = app.trackId }
            if (app.price ?? 0) == 0 {
                do {
                    _ = try await withTimeout(seconds: 50, operation: { @Sendable in
                        await PurchaseManager.shared.purchaseAppIfNeeded(
                            appIdentifier: String(app.trackId),
                            account: account,
                            countryCode: account.countryCode,
                            isFree: true
                        )
                    })
                    await MainActor.run {
                        _ = purchasedTrackIds.insert(app.trackId)
                    }
                } catch is SearchTimeoutError {
                    let owned = await quickOwnershipCheck(app, account: account)
                    if owned {
                        await MainActor.run { _ = purchasedTrackIds.insert(app.trackId) }
                    }
                } catch {
                }
            } else {
                let check = await PurchaseManager.shared.checkAppOwnership(
                    appIdentifier: String(app.trackId),
                    account: account,
                    countryCode: account.countryCode
                )
                if case .success(true) = check {
                    await MainActor.run { _ = purchasedTrackIds.insert(app.trackId) }
                }
            }
            await MainActor.run { purchasingTrackId = nil }
        }
    }
    private var filteredDelistedEntries: [DelistedAppDatabase.Entry] {
        let needle = delistedFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return dbEntries }
        return dbEntries.filter { entry in
            if entry.name.lowercased().contains(needle) { return true }
            if entry.bundleId.lowercased().contains(needle) { return true }
            if entry.trackId > 0 && String(entry.trackId).contains(needle) { return true }
            return entry.aliases.contains { $0.lowercased().contains(needle) }
        }
    }

    var directEntrySheet: some SwiftUI.View {
        NavigationView {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .foregroundColor(themeManager.textSecondary)
                    TextField("bundleId / trackId", text: $directInput)
                        .font(.app(.body))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { resolveDirect() }
                    Button {
                        resolveDirect()
                    } label: {
                        Image(systemName: "arrow.forward.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(themeManager.accentForeground)
                    }
                    .buttonStyle(.plain)
                    .disabled(directInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(12)
                .themedGlassCard(cornerRadius: 12)
                .padding(.horizontal, 16)
                .padding(.top, 10)

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(themeManager.textSecondary)
                    TextField("delisted_filter_placeholder".localized, text: $delistedFilter)
                        .font(.app(.subheadline))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !delistedFilter.isEmpty {
                        Button {
                            delistedFilter = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundColor(themeManager.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .themedGlassCard(cornerRadius: 10)
                .padding(.horizontal, 16)

                HStack(spacing: 8) {
                    Text(String(format: "delisted_count_summary".localized, filteredDelistedEntries.count))
                        .font(.app(.caption))
                        .foregroundColor(themeManager.textSecondary)
                    Spacer()
                    if delistedRemaining > 0 {
                        ProgressView()
                            .controlSize(.mini)
                        Text(String(format: "delisted_scanning_remaining".localized, delistedRemaining))
                            .font(.app(.caption))
                            .foregroundColor(themeManager.textSecondary)
                    }
                }
                .padding(.horizontal, 20)

                List {
                    if filteredDelistedEntries.isEmpty {
                        HStack {
                            Spacer()
                            VStack(spacing: 10) {
                                if delistedRemaining > 0 {
                                    ProgressView()
                                    Text(String(format: "delisted_scanning_remaining".localized, delistedRemaining))
                                        .font(.app(.subheadline))
                                        .foregroundColor(themeManager.textSecondary)
                                } else {
                                    Image(systemName: "tray")
                                        .font(.system(size: 32, weight: .light))
                                        .foregroundColor(themeManager.textSecondary)
                                    Text("delisted_empty".localized)
                                        .font(.app(.subheadline))
                                        .foregroundColor(themeManager.textSecondary)
                                }
                            }
                            .padding(.vertical, 48)
                            Spacer()
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(filteredDelistedEntries) { entry in
                            Button {
                                guard entry.trackId > 0 else { return }
                                openTrackId(entry)
                            } label: {
                                HStack(spacing: 12) {
                                    let iconString = entry.iconURL
                                        ?? PurchasedIconCache.shared.icon(for: String(entry.trackId))?.absoluteString
                                        ?? ""
                                    if let iconURL = URL(string: iconString), !iconString.isEmpty {
                                        ArtworkView(
                                            url: iconURL,
                                            pointSize: CGSize(width: 40, height: 40),
                                            placeholderColor: themeManager.fillTertiary,
                                            contentMode: .fill,
                                            cornerRadius: AppCorner.r(10),
                                            showsBorder: false,
                                            loadingAnimation: false
                                        )
                                        .frame(width: 40, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(10), style: .continuous))
                                    } else {
                                        RoundedRectangle(cornerRadius: AppCorner.r(10), style: .continuous)
                                            .fill(themeManager.fillTertiary)
                                            .overlay(
                                                Image(systemName: "app.fill")
                                                    .font(.system(size: 16, weight: .medium))
                                                    .foregroundColor(themeManager.textSecondary.opacity(0.6))
                                            )
                                            .frame(width: 40, height: 40)
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(entry.name)
                                                .font(.app(size: 15, weight: .medium))
                                                .foregroundColor(themeManager.textPrimary)
                                                .lineLimit(1)
                                            Text("delisted_verified".localized)
                                                .font(.app(size: 10, weight: .semibold))
                                                .foregroundColor(themeManager.statusDanger)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(
                                                    Capsule()
                                                        .fill(themeManager.statusDanger.opacity(0.14))
                                                )
                                        }
                                        Text(entry.trackId > 0 ? "ID \(entry.trackId)" : entry.bundleId)
                                            .font(.app(.caption))
                                            .foregroundColor(themeManager.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if entry.trackId > 0 {
                                        Image(systemName: "chevron.right")
                                            .font(.app(.caption))
                                            .foregroundColor(themeManager.textSecondary)
                                    } else {
                                        Image(systemName: "questionmark.circle")
                                            .font(.app(.caption))
                                            .foregroundColor(themeManager.textSecondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(.plain)
                            .disabled(entry.trackId <= 0)
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .glassListBackground()
            .navigationTitle("legacy_apps_delisted".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        Task { await rescanDelistedApps() }
                    } label: {
                        Text("refresh".localized)
                            .foregroundColor(themeManager.accentForeground)
                    }
                    .disabled(isRescanningDelisted || appStore.selectedAccount == nil)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("back".localized) { showDirectSheet = false }
                        .foregroundColor(themeManager.accentForeground)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    func loadDelistedData() async {
        let account = appStore.selectedAccount
        let email = account?.email
        let ownedCount = await Task.detached { DelistedAppDatabase.ownedCandidateCount(email: email) }.value
        if ownedCount == 0, let account {
            if let cached = PurchasedListCache.shared.list(for: account.dsPersonId), !cached.isEmpty {
                await Task.detached { DelistedAppDatabase.seedFromOwned(cached, accountEmail: account.email) }.value
            } else if let list = try? await PurchaseHistoryService.ownedApps(account: account), !list.isEmpty {
                await Task.detached { DelistedAppDatabase.seedFromOwned(list, accountEmail: account.email) }.value
                PurchasedListCache.shared.store(list, for: account.dsPersonId)
            }
        }
        await reloadDelistedEntries()
        async let scanTask: Void = verifyDelistedBatch()
        async let iconTask: Void = backfillDelistedIcons()
        _ = await (scanTask, iconTask)
        await reloadDelistedEntries()
    }

    func rescanDelistedApps() async {
        let email = appStore.selectedAccount?.email
        await Task.detached { DelistedAppDatabase.resetVerificationForRescan(email: email) }.value
        await reloadDelistedEntries()
        async let scanTask: Void = verifyDelistedBatch()
        async let iconTask: Void = backfillDelistedIcons()
        _ = await (scanTask, iconTask)
        await reloadDelistedEntries()
    }

    private nonisolated static let iconFetchSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost = 24
        config.httpShouldUsePipelining = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        ]
        return URLSession(configuration: config)
    }()

    func backfillDelistedIcons() async {
        let email = appStore.selectedAccount?.email
        let allMissing = await Task.detached {
            DelistedAppDatabase.delistedMissingIcons(email: email, limit: 1000)
        }.value
        guard !allMissing.isEmpty, !Task.isCancelled else { return }

        let region = appStore.selectedAccount?.countryCode
            ?? Locale.current.region?.identifier
            ?? "US"
        let asoMissing = allMissing
        if !asoMissing.isEmpty, !Task.isCancelled {
            var asoIcons: [Int: String] = [:]
            var asoFlushAt = Date()
            await withTaskGroup(of: (Int, String?).self) { group in
                var index = 0
                var active = 0
                func enqueue() {
                    while index < asoMissing.count && active < 12 {
                        let trackId = asoMissing[index].trackId
                        index += 1
                        active += 1
                        group.addTask {
                            if let icon = await Self.fetchAsoBirdIcon(trackId: trackId) {
                                return (trackId, icon)
                            }
                            return (trackId, await Self.fetchAppleCensorshipIcon(trackId: trackId))
                        }
                    }
                }
                enqueue()
                while let (trackId, icon) = await group.next() {
                    active -= 1
                    if let icon, !icon.isEmpty { asoIcons[trackId] = icon }
                    if asoIcons.count >= 8 || Date().timeIntervalSince(asoFlushAt) >= 1.0 {
                        let snapshot = asoIcons
                        asoIcons.removeAll(keepingCapacity: true)
                        asoFlushAt = Date()
                        await Task.detached { DelistedAppDatabase.updateIcons(snapshot) }.value
                        await self.reloadDelistedEntries()
                    }
                    enqueue()
                }
            }
            if !asoIcons.isEmpty {
                let snapshot = asoIcons
                await Task.detached { DelistedAppDatabase.updateIcons(snapshot) }.value
                await self.reloadDelistedEntries()
            }
        }

        let lookupCandidates = await Task.detached {
            DelistedAppDatabase.delistedMissingIcons(email: email, limit: 1000)
        }.value
        var lookupIcons: [Int: String] = [:]
        var lookupFlushAt = Date()
        var processed = 0
        await withTaskGroup(of: (Int, String?).self) { group in
            var index = 0
            var active = 0
            func enqueue() {
                while index < lookupCandidates.count && active < 3 {
                    let item = lookupCandidates[index]
                    index += 1
                    active += 1
                    group.addTask {
                        var icon = await Self.lookupIconCheap(trackId: item.trackId, region: "us")
                        if icon == nil, region.lowercased() != "us" {
                            icon = await Self.lookupIconCheap(trackId: item.trackId, region: region)
                        }
                        if icon == nil {
                            let hit = await Self.lookupAcrossRegions(trackId: item.trackId, accountRegion: region)
                            icon = hit?.artworkUrl512 ?? hit?.artworkUrl100
                        }
                        return (item.trackId, icon)
                    }
                }
            }
            enqueue()
            while let (trackId, icon) = await group.next() {
                active -= 1
                processed += 1
                if let icon, !icon.isEmpty { lookupIcons[trackId] = icon }
                if lookupIcons.count >= 40 || Date().timeIntervalSince(lookupFlushAt) >= 5.0 {
                    let snapshot = lookupIcons
                    lookupIcons.removeAll(keepingCapacity: true)
                    lookupFlushAt = Date()
                    await Task.detached { DelistedAppDatabase.updateIcons(snapshot) }.value
                    await self.reloadDelistedEntries()
                }
                if processed % 30 == 0 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                enqueue()
            }
        }
        if !lookupIcons.isEmpty {
            let snapshot = lookupIcons
            await Task.detached { DelistedAppDatabase.updateIcons(snapshot) }.value
            await self.reloadDelistedEntries()
        }

        let fallbackAll = await Task.detached {
            DelistedAppDatabase.delistedMissingIcons(email: email, limit: 1000)
        }.value
        let fallbackMissing = Array(fallbackAll.prefix(300))
        let agzyCandidates = fallbackMissing.filter { $0.trackId >= 640000000 }

        var pendingIcons: [Int: String] = [:]
        var lastFlush = Date()

        await withTaskGroup(of: (Int, String?, Bool).self) { group in
            var amIndex = 0
            var agzyIndex = 0
            var activeAM = 0
            var activeAgzy = 0
            let maxAM = 20
            let maxAgzy = 8

            while amIndex < fallbackMissing.count && activeAM < maxAM {
                let tid = fallbackMissing[amIndex].trackId
                amIndex += 1
                activeAM += 1
                group.addTask { (tid, await Self.fetchAppMagicIcon(trackId: tid), false) }
            }
            while agzyIndex < agzyCandidates.count && activeAgzy < maxAgzy {
                let item = agzyCandidates[agzyIndex]
                agzyIndex += 1
                activeAgzy += 1
                group.addTask { (item.trackId, await Self.fetchAgzyIcon(trackId: item.trackId, name: item.name), true) }
            }

            while let (trackId, icon, wasAgzy) = await group.next() {
                if wasAgzy {
                    activeAgzy -= 1
                } else {
                    activeAM -= 1
                }
                if let icon, !icon.isEmpty {
                    pendingIcons[trackId] = icon
                }
                if pendingIcons.count >= 12 || Date().timeIntervalSince(lastFlush) >= 2.0 {
                    let snapshot = pendingIcons
                    pendingIcons.removeAll(keepingCapacity: true)
                    lastFlush = Date()
                    await Task.detached {
                        DelistedAppDatabase.updateIcons(snapshot)
                    }.value
                    await self.reloadDelistedEntries()
                }
                if !Task.isCancelled {
                    if wasAgzy {
                        if agzyIndex < agzyCandidates.count {
                            let nextAgzy = agzyCandidates[agzyIndex]
                            agzyIndex += 1
                            activeAgzy += 1
                            group.addTask { (nextAgzy.trackId, await Self.fetchAgzyIcon(trackId: nextAgzy.trackId, name: nextAgzy.name), true) }
                        }
                    } else if amIndex < fallbackMissing.count {
                        let nextAM = fallbackMissing[amIndex].trackId
                        amIndex += 1
                        activeAM += 1
                        group.addTask { (nextAM, await Self.fetchAppMagicIcon(trackId: nextAM), false) }
                    }
                }
            }
        }

        if !pendingIcons.isEmpty {
            let snapshot = pendingIcons
            await Task.detached {
                DelistedAppDatabase.updateIcons(snapshot)
            }.value
            await self.reloadDelistedEntries()
        }
        guard !Task.isCancelled else { return }

        let remaining = await Task.detached {
            DelistedAppDatabase.delistedMissingIcons(email: email, limit: 500)
        }.value
        guard !remaining.isEmpty, !Task.isCancelled else { return }

        let firstProbe = Array(remaining.prefix(50).map(\.trackId))
        let probeIcons = await Self.fetchSensorTowerIcons(trackIds: firstProbe)
        guard !probeIcons.isEmpty, !Task.isCancelled else { return }

        await Task.detached { DelistedAppDatabase.updateIcons(probeIcons) }.value
        await reloadDelistedEntries()

        let restIds = Array(remaining.dropFirst(50).map(\.trackId))
        for chunk in stride(from: 0, to: restIds.count, by: 50) {
            if Task.isCancelled { break }
            let slice = Array(restIds[chunk..<min(chunk + 50, restIds.count)])
            let icons = await Self.fetchSensorTowerIcons(trackIds: slice)
            if !icons.isEmpty {
                await Task.detached { DelistedAppDatabase.updateIcons(icons) }.value
                await reloadDelistedEntries()
            }
        }
    }

    nonisolated static func lookupIconCheap(trackId: Int, region: String) async -> String? {
        guard trackId > 0 else { return nil }
        let hit = try? await iTunesClient.shared.lookup(trackId: trackId, countryCode: region)
        return hit?.artworkUrl512 ?? hit?.artworkUrl100
    }

    nonisolated static func fetchAsoBirdIcon(trackId: Int) async -> String? {
        guard trackId > 0,
              let url = URL(string: "https://asobird.com/apps/us/\(trackId)"),
              let regex = try? NSRegularExpression(
                  pattern: #"<meta[^>]+property="og:image"[^>]+content="([^"]+)""#
              ) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        guard !Task.isCancelled,
              let (data, response) = try? await iconFetchSession.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else { return nil }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        let candidate = ns.substring(with: match.range(at: 1))
        return candidate.contains("mzstatic.com/image/thumb/") ? candidate : nil
    }

    nonisolated static func fetchAppleCensorshipIcon(trackId: Int) async -> String? {
        guard trackId > 0,
              let url = URL(string: "https://applecensorship.com/zh/app-store-monitor/app/\(trackId)"),
              let regex = try? NSRegularExpression(pattern: #"https://is\d+-ssl\.mzstatic\.com/image/thumb/[^"'\\<>\s]+"#) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        guard !Task.isCancelled,
              let (data, response) = try? await iconFetchSession.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else { return nil }
        let ns = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let candidate = ns.substring(with: match.range)
            if candidate.contains("512x512") { return candidate }
        }
        return nil
    }

    nonisolated static func fetchAppMagicIcon(trackId: Int) async -> String? {
        guard trackId > 0,
              let url = URL(string: "https://appmagic.rocks/iphone/app/\(trackId)") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        guard !Task.isCancelled,
              let (data, response) = try? await iconFetchSession.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: #"https://is\d+-ssl\.mzstatic\.com/image/thumb/[^"'\\<>\s]+"#) else {
            return nil
        }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let candidate = ns.substring(with: match.range)
            if !candidate.contains("Placeholder.mill") {
                return candidate
            }
        }
        return nil
    }

    nonisolated static func fetchAgzyIcon(trackId: Int, name: String) async -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trackId > 0, !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        for cc in ["us", "cn"] {
            if Task.isCancelled { return nil }
            guard let url = URL(string: "https://app.agzy.cn/searchApp?country=\(cc)&name=\(encoded)&limit=10") else {
                continue
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 6
            if let (data, response) = try? await iconFetchSession.data(for: request),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = obj["data"] as? [[String: Any]] {
                for item in list {
                    if intValue(item["appId"]) == trackId,
                       let pic = item["pic"] as? String, !pic.isEmpty {
                        return pic.replacingOccurrences(of: "60x60bb", with: "150x150bb")
                    }
                }
            }
        }
        return nil
    }

    nonisolated static func fetchSensorTowerIcons(trackIds: [Int]) async -> [Int: String] {
        guard !trackIds.isEmpty else { return [:] }
        let joined = trackIds.map(String.init).joined(separator: ",")
        guard let url = URL(string: "https://app.sensortower.com/api/ios/apps?app_ids=\(joined)") else {
            return [:]
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard !Task.isCancelled,
              let (data, response) = try? await iconFetchSession.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let apps = obj["apps"] as? [[String: Any]] else {
            return [:]
        }
        var icons: [Int: String] = [:]
        for item in apps {
            guard let appId = intValue(item["app_id"]), appId > 0 else { continue }
            let raw = (item["icon_url"] as? String)
                ?? (item["icon_url_60"] as? String)
                ?? ""
            if !raw.isEmpty {
                icons[appId] = raw
            }
        }
        return icons
    }

    @MainActor
    func reloadDelistedEntries() async {
        let email = appStore.selectedAccount?.email
        let entries = await Task.detached { DelistedAppDatabase.confirmedEntries(email: email) }.value
        let remaining = await Task.detached { DelistedAppDatabase.unverifiedOwnedCount(email: email) }.value
        dbEntries = entries
        delistedRemaining = remaining
    }

    func verifyDelistedBatch() async {
        guard !isRescanningDelisted else { return }
        isRescanningDelisted = true
        defer { isRescanningDelisted = false }
        let email = appStore.selectedAccount?.email
        var regionSet: [String] = []
        for raw in [appStore.selectedAccount?.countryCode ?? "US", "US", "CN"] {
            let lowered = raw.lowercased()
            if !lowered.isEmpty, !regionSet.contains(lowered) {
                regionSet.append(lowered)
            }
        }
        var lastBatchIDs: Set<Int> = []
        while !Task.isCancelled {
            let batch = await Task.detached { DelistedAppDatabase.unverifiedOwned(email: email, limit: 150) }.value
            if batch.isEmpty { break }
            let batchIds = batch.map(\.trackId).filter { $0 > 0 }
            if batchIds.isEmpty { break }
            if Set(batchIds) == lastBatchIDs { break }
            lastBatchIDs = Set(batchIds)
            delistedRemaining = await Task.detached { DelistedAppDatabase.unverifiedOwnedCount(email: email) }.value

            var liveIds = Set<Int>()
            var failedRegion = false
            await withTaskGroup(of: Set<Int>?.self) { group in
                for cc in regionSet {
                    group.addTask {
                        await Self.lookupExistingTrackIds(ids: batchIds, country: cc)
                    }
                }
                for await found in group {
                    guard let found else {
                        failedRegion = true
                        continue
                    }
                    liveIds.formUnion(found)
                }
            }
            if failedRegion { break }

            let verifiedLive = liveIds
            let verifiedChecked = Set(batchIds)
            await Task.detached {
                DelistedAppDatabase.markVerifiedBatch(liveIds: verifiedLive, checkedIds: verifiedChecked)
            }.value
            await reloadDelistedEntries()
        }
        await reloadDelistedEntries()
    }

    nonisolated static func lookupExistingTrackIds(ids: [Int], country: String) async -> Set<Int>? {
        guard !ids.isEmpty else { return [] }
        let joined = ids.map(String.init).joined(separator: ",")
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(joined)&country=\(country)") else {
            return nil
        }
        for attempt in 0..<2 {
            if Task.isCancelled { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("iTunes/12.0", forHTTPHeaderField: "User-Agent")
            if let (data, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = obj["results"] as? [[String: Any]] {
                var existing = Set<Int>()
                for item in results {
                    if let trackId = intValue(item["trackId"]), trackId > 0 {
                        existing.insert(trackId)
                    }
                }
                return existing
            }
            if attempt == 0 {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        return nil
    }
    var appIDLookupSheet: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(themeManager.textSecondary)
                    TextField("app_id_lookup_placeholder".localized, text: $appIDQuery)
                        .font(.app(.body))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { runAppIDLookup() }
                    if !appIDQuery.isEmpty {
                        Button {
                            appIDQuery = ""
                            appIDResults = []
                            appIDLookupError = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(themeManager.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        runAppIDLookup()
                    } label: {
                        Image(systemName: "arrow.forward.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(themeManager.accentForeground)
                    }
                    .buttonStyle(.plain)
                    .disabled(appIDQuery.trimmingCharacters(in: .whitespaces).isEmpty || isLookingUpAppID)
                }
                .padding(12)
                .themedGlassCard(cornerRadius: 12)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                if isLookingUpAppID {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("app_id_lookup_searching".localized)
                            .font(.app(.caption))
                            .foregroundColor(themeManager.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if appIDResults.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "number.circle")
                            .font(.system(size: 34, weight: .light))
                            .foregroundColor(themeManager.textSecondary)
                        Text(appIDLookupError ?? "app_id_lookup_hint".localized)
                            .font(.app(.subheadline))
                            .foregroundColor(themeManager.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(appIDResults, id: \.trackId) { app in
                            appIDResultRow(app)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .glassListBackground()
            .navigationTitle("app_id_lookup".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("back".localized) { showAppIDSheet = false }
                        .foregroundColor(themeManager.accentForeground)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
    private func appIDResultRow(_ app: iTunesSearchResult) -> some View {
        HStack(spacing: 12) {
            ArtworkView(
                url: app.artworkUrl100.flatMap { URL(string: $0) },
                pointSize: CGSize(width: 46, height: 46),
                placeholderColor: themeManager.accentColor.opacity(0.12),
                contentMode: .fill,
                cornerRadius: AppCorner.r(10),
                showsBorder: false,
                loadingAnimation: false
            )
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: AppCorner.r(10), style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(app.trackName)
                    .font(.app(size: 15, weight: .semibold))
                    .foregroundColor(themeManager.textPrimary)
                    .lineLimit(1)
                if !app.bundleId.isEmpty {
                    Text(app.bundleId)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text("App ID \(app.trackId)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(themeManager.accentForeground)
            }
            Spacer(minLength: 6)
            Button {
                copyAppID(app.trackId)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(themeManager.accentForeground)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(themeManager.accentColor.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("App ID \(app.trackId)")
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { copyAppID(app.trackId) }
    }
    private func copyAppID(_ trackId: Int) {
        UIPasteboard.general.string = "\(trackId)"
        SoundEffects.play(.copy)
        ToastCenter.shared.success("source_browser_copied".localized)
    }
    private func runAppIDLookup() {
        let query = appIDQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isLookingUpAppID else { return }
        SoundEffects.play(.scan)
        appIDLookupError = nil
        isLookingUpAppID = true
        let region = appStore.selectedAccount?.countryCode ?? "US"
        let family = searchType
        Task {
            var hits: [iTunesSearchResult] = []
            switch Self.classifySearchTerm(query) {
            case .trackId(let id):
                if let hit = await Self.lookupAcrossRegions(trackId: id, accountRegion: region) {
                    hits = [hit]
                } else {
                    let enriched = await Self.resolveDelistedApp(Self.placeholderResult(trackId: id))
                    if !enriched.trackName.isEmpty { hits = [enriched] }
                }
            case .bundleId(let bid):
                if let hit = await Self.lookupAcrossRegions(bundleId: bid, accountRegion: region) {
                    hits = [hit]
                } else if let entry = AppDirectory.shared.entry(forBundleId: bid),
                          let legacy = Self.legacyResult(from: entry) {
                    hits = [legacy]
                }
            case .keyword(let term):
                if let list = try? await iTunesClient.shared.search(term: term, limit: 30, countryCode: region, deviceFamily: family) {
                    hits = list
                }
                var seen = Set(hits.map(\.trackId))
                let curated = await fetchCuratedApps(term: term, country: region)
                for item in curated where seen.insert(item.trackId).inserted {
                    hits.insert(item, at: 0)
                }
                let legacy = await fetchLegacyApps(term: term, exclude: Set(hits.map(\.bundleId)))
                for item in legacy where seen.insert(item.trackId).inserted {
                    hits.append(item)
                }
            }
            await MainActor.run {
                guard query == appIDQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                appIDResults = hits
                appIDLookupError = hits.isEmpty ? "app_id_lookup_empty".localized : nil
                isLookingUpAppID = false
            }
        }
    }
    private func resolveDirect() {
        let input = directInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        SoundEffects.play(.scan)
        let region = appStore.selectedAccount?.countryCode
            ?? Locale.current.region?.identifier
            ?? "US"
        if case .trackId(let trackId) = Self.classifySearchTerm(input) {
            openTrackId(trackId)
            return
        }
        let bundleId = input
        Task {
            let hit = await Self.lookupAcrossRegions(bundleId: bundleId, accountRegion: region)
            await MainActor.run {
                if let hit {
                    searchResult.insert(hit, at: 0)
                } else if let entry = AppDirectory.shared.entry(forBundleId: bundleId),
                          let result = Self.legacyResult(from: entry) {
                    legacyResults.insert(result, at: 0)
                } else {
                    purchaseAlertText = "api_err_app_not_found".localized
                    showPurchaseAlert = true
                }
                showDirectSheet = false
                directInput = ""
            }
        }
    }
    private func openTrackId(_ entry: DelistedAppDatabase.Entry) {
        let regions = appStore.selectedAccount?.countryCode
            ?? Locale.current.region?.identifier
            ?? "US"
        showDirectSheet = false
        directInput = ""
        Task {
            var app: iTunesSearchResult?
            if entry.trackId > 0 {
                app = await Self.lookupAcrossRegions(trackId: entry.trackId, accountRegion: regions)
            }
            if app == nil, entry.trackId > 0 {
                app = Self.delistedResult(fromDB: entry)
            }
            if app == nil, entry.bundleId.lowercased().hasPrefix("bundled:") {
                let bundleId = String(entry.bundleId.dropFirst("bundled:".count))
                app = await Self.lookupAcrossRegions(bundleId: bundleId, accountRegion: regions)
            }
            guard let app, !app.trackName.isEmpty else {
                await MainActor.run {
                    purchaseAlertText = "api_err_app_not_found".localized
                    showPurchaseAlert = true
                }
                return
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
            await MainActor.run {
                loadVersionsForApp(app)
            }
            AppDirectory.shared.record(apps: [app])
        }
    }
    private func openTrackId(_ trackId: Int) {
        guard trackId > 0 else { return }
        let regions = appStore.selectedAccount?.countryCode
            ?? Locale.current.region?.identifier
            ?? "US"
        Task {
            var result = await Self.lookupAcrossRegions(trackId: trackId, accountRegion: regions)
            if result == nil {
                let enriched = await Self.resolveDelistedApp(Self.placeholderResult(trackId: trackId))
                if !enriched.trackName.isEmpty { result = enriched }
            }
            await MainActor.run {
                if let result {
                    searchResult.insert(result, at: 0)
                } else {
                    purchaseAlertText = "api_err_app_not_found".localized
                    showPurchaseAlert = true
                }
                showDirectSheet = false
                directInput = ""
            }
        }
    }
    private func quickOwnershipCheck(_ app: iTunesSearchResult, account: Account) async -> Bool {
        let result = try? await withTimeout(seconds: 30, operation: { @Sendable in
            await PurchaseManager.shared.checkAppOwnership(
                appIdentifier: String(app.trackId),
                account: account,
                countryCode: account.countryCode
            )
        })
        guard let result, case .success(let owned) = result else { return false }
        return owned
    }
}
