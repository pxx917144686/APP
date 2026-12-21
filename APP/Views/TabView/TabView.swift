import SwiftUI
import UIKit

enum TabEnum: String, CaseIterable, Hashable, Identifiable {
    var id: String { rawValue }

    case settings
    case downloads
    case testflight
    case sign
    case search

    var title: String {
        switch self {
        case .settings:  return "tab_settings".localized
        case .downloads:  return "tab_downloads".localized
        case .testflight: return "tab_testflight_short".localized
        case .sign:       return "tab_sign".localized
        case .search:     return "tab_search".localized
        }
    }

    var icon: String {
        switch self {
        case .settings:  return "gearshape.fill"
        case .downloads:  return "arrow.down.circle.fill"
        case .testflight: return "paperplane.fill"
        case .sign:       return "signature"
        case .search:     return "magnifyingglass.circle.fill"
        }
    }

    @ViewBuilder
    static func view(for tab: TabEnum, themeManager: ThemeManager, tabBarStyleManager: TabBarStyleManager) -> some View {
        switch tab {
        case .settings:
            SettingsView()
                .environment(themeManager)
                .environmentObject(tabBarStyleManager)
        case .downloads:
            NavigationStack {
                DownloadView()
                    .environment(themeManager)
                    .environmentObject(tabBarStyleManager)
            }
        case .testflight:
            NavigationStack {
                TestFlightDownloadView(showsCloseButton: false, showsNavigationStack: false)
                    .environment(themeManager)
            }
        case .sign:
            NavigationStack {
                SignView()
                    .environment(themeManager)
                    .environmentObject(tabBarStyleManager)
            }
        case .search:
            SearchView()
                .environment(themeManager)
                .environmentObject(tabBarStyleManager)
        }
    }
}

private struct TabBarMinimizeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

struct TabbarView: View {
    @State private var selectedTab: TabEnum = .search
    @ObservedObject private var tabOrder = TabOrderStore.shared
    @ObservedObject private var router = TabRouter.shared
    @Environment(ThemeManager.self) var themeManager
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var prewarmingSettingsTab = false

    private static let floatingTabMinWidth: CGFloat = 44

    private var usesFloatingTabBar: Bool {
        tabBarStyleManager.currentStyle == .floatingCard
    }

    var body: some View {
        ZStack {
            LiquidGlassBackdrop()
                .ignoresSafeArea()

            tabRoot
        }
        .navigationViewStyle(.stack)
        .tint(themeManager.accentColor)
        .background(themeManager.backgroundColor)
        .background {
            if prewarmingSettingsTab {
                TabEnum.view(for: .settings, themeManager: themeManager, tabBarStyleManager: tabBarStyleManager)
                    .frame(width: 1, height: 1)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onAppear {
            UserDefaults.standard.removeObject(forKey: "initialTab")
            AnalyticsManager.shared.trackScreen(selectedTab.rawValue)
            updateTabBarAppearance()
            if let requested = router.requested {
                router.requested = nil
                selectedTab = requested
            }
            scheduleSettingsTabPrewarm()
        }
        .onChange(of: selectedTab) { _, newValue in
            AnalyticsManager.shared.trackScreen(newValue.rawValue)
            SoundEffects.play(.tab)
            Haptics.selection()
            updateTabBarAppearance()
        }
        .onChange(of: router.requested) { _, newValue in
            guard let newValue else { return }
            router.requested = nil
            activateTab(newValue)
        }
        .onChange(of: themeManager.accentColor) {
            updateTabBarAppearance()
        }
        .onChange(of: themeManager.selectedTheme) {
            updateTabBarAppearance()
        }
        .onChange(of: tabBarStyleManager.currentStyle) {
            updateTabBarAppearance()
        }
        .onChange(of: themeManager.useCustomBackground) {
            updateTabBarAppearance()
        }
        .onChange(of: themeManager.liquidGlassEnabled) {
            updateTabBarAppearance()
        }
    }

    private func scheduleSettingsTabPrewarm() {
        guard !prewarmingSettingsTab else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard selectedTab != .settings else { return }
            prewarmingSettingsTab = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                prewarmingSettingsTab = false
            }
        }
    }

    @ViewBuilder
    private var tabRoot: some View {
        if #available(iOS 18.0, *) {
            if usesFloatingTabBar {
                floatingCardTabView
            } else {
                systemTabView
            }
        } else {
            standardTabView
        }
    }

    private var systemTabView: some View {
        standardTabView
    }

    @ViewBuilder
    private var standardTabView: some View {
        if #available(iOS 18.0, *) {
            modernStandardTabView
        } else {
            legacyStandardTabView
        }
    }

    @available(iOS 18.0, *)
    private var modernStandardTabView: some View {
        TabView(selection: $selectedTab) {
            ForEach(tabOrder.order.filter { $0 != .search }, id: \.self) { tab in
                Tab(value: tab) {
                    tabContent(for: tab)
                } label: {
                    Label(tab.title, systemImage: tab.icon)
                }
            }

            Tab(value: TabEnum.search, role: .search) {
                tabContent(for: .search)
            } label: {
                Label(TabEnum.search.title, systemImage: TabEnum.search.icon)
            }
        }

        .modifier(TabBarMinimizeModifier())
    }

    @ViewBuilder
    private var legacyStandardTabView: some View {
        TabView(selection: $selectedTab) {
            ForEach(tabOrder.order, id: \.self) { tab in
                tabContent(for: tab)
                    .tabItem {
                        Label {
                            Text(tab.title)
                        } icon: {
                            Image(systemName: tab.icon)
                        }
                    }
                    .tag(tab)
            }
        }

    }

    private var floatingCardTabView: some View {
        GeometryReader { geo in
            let barHeight = floatingEffectiveHeight(for: geo.size.width)
            let bottomPadding = floatingBottomPadding(safeAreaBottom: geo.safeAreaInsets.bottom)
            ZStack(alignment: .bottom) {
                standardTabView
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Color.clear
                            .frame(height: max(0, barHeight + tabBarStyleManager.floatingConfig.bottomOffset))
                    }

                floatingTabBarContent(height: barHeight)
                    .padding(.horizontal, floatingHorizontalPadding(for: geo.size.width, barHeight: barHeight))
                    .padding(.bottom, bottomPadding)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    @ViewBuilder
    private func tabContent(for tab: TabEnum) -> some SwiftUI.View {
        TabEnum.view(for: tab, themeManager: themeManager, tabBarStyleManager: tabBarStyleManager)
            .modifier(TabContentEntrance(tab: tab, selection: selectedTab))
            .toolbar(
                usesFloatingTabBar ? .hidden : .visible,
                for: .tabBar
            )
            .toolbarBackground(.hidden, for: .tabBar)
            #if DEBUG
            .onAppear { FrameHitchMonitor.shared.start(label: tab.rawValue, duration: 7) }
            #endif
    }

    private func select(_ tab: TabEnum) {
        if selectedTab == tab {
            SoundEffects.play(.tab)
        }
        InteractionTiming.perform {
            activateTab(tab)
        }
    }

    /// 切换选中标签：.sign/.search 维持既有的瞬时切换，其余带动画。
    private func activateTab(_ tab: TabEnum) {
        guard tab != .sign, tab != .search, !reduceMotion else {
            selectedTab = tab
            return
        }
        withAnimation(AppMotion.pill) {
            selectedTab = tab
        }
    }

    private func floatingTabsMinWidth() -> CGFloat {
        CGFloat(TabOrderStore.reorderable.count - 1) * Self.floatingTabMinWidth + 16
    }

    private func floatingEffectiveHeight(for width: CGFloat) -> CGFloat {
        let config = tabBarStyleManager.floatingConfig
        let reserved = floatingTabsMinWidth() + 16 + 16
        let roomForBar = width - reserved
        return max(FloatingTabBarConfig.minHeight, min(config.height, roomForBar))
    }

    private func floatingBottomPadding(safeAreaBottom: CGFloat) -> CGFloat {
        let config = tabBarStyleManager.floatingConfig
        return max(safeAreaBottom + config.bottomOffset, 8)
    }

    private func floatingHorizontalPadding(for width: CGFloat, barHeight: CGFloat) -> CGFloat {
        let config = tabBarStyleManager.floatingConfig
        let contentMinWidth = floatingTabsMinWidth() + 16 + barHeight
        let roomForPadding = max(0, width - contentMinWidth)
        return min(config.horizontalPadding, roomForPadding / 2)
    }

    private var glassShadowOpacity: Double { themeManager.glassStyle?.shadowOpacity ?? 0.18 }

    private var glassShadowRadius: CGFloat { themeManager.glassStyle?.shadowRadius ?? 20 }

    private var glassShadowOffsetY: CGFloat { themeManager.glassStyle?.shadowOffsetY ?? 8 }

    private func floatingTabBarContent(height: CGFloat) -> some View {
        let config = tabBarStyleManager.floatingConfig
        let tabHeight = height
        let cornerRadius = min(config.cornerRadius, tabHeight / 2)
        let verticalPadding = max(4, min(10, tabHeight * 0.125))

        return HStack(spacing: 16) {
            HStack(spacing: 0) {
                ForEach(tabOrder.order.filter { $0 != .search }, id: \.self) { tab in
                    tabButton(for: tab, height: tabHeight)
                        .frame(minWidth: Self.floatingTabMinWidth, maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, verticalPadding)
            .frame(height: tabHeight)
            .animation(AppMotion.standard, value: selectedTab)
            .liquidGlassSurface(cornerRadius: cornerRadius, live: true, interactive: true, showsRim: !themeManager.isDarkMode)

            Button {
                select(.search)
            } label: {
                ZStack {
                    if selectedTab == .search {
                        Circle()
                            .fill(themeManager.accentColor.hdrAccent)
                            .shadow(
                                color: Color.black.opacity(glassShadowOpacity),
                                radius: glassShadowRadius,
                                y: glassShadowOffsetY
                            )
                    }

                    Image(systemName: "magnifyingglass")
                        .font(.system(size: tabHeight * 0.42, weight: .semibold))
                        .foregroundStyle(selectedTab == .search ? themeManager.onAccent : themeManager.textPrimary.opacity(0.75))
                }
                .frame(width: tabHeight, height: tabHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    private func tabButton(for tab: TabEnum, height: CGFloat) -> some View {
        let verticalPadding = max(4, min(10, height * 0.125))
        let contentHeight = max(12, height - verticalPadding * 2)
        return Button {
            select(tab)
        } label: {
            VStack(spacing: max(1, min(4, contentHeight * 0.07))) {
                Image(systemName: tab.icon)
                    .font(.system(size: min(22, contentHeight * 0.54), weight: selectedTab == tab ? .semibold : .regular))
                    .scaleEffect(selectedTab == tab ? 1.06 : 1)
                    .foregroundStyle(selectedTab == tab ? themeManager.accentForeground : themeManager.textSecondary.opacity(0.85))
                    .animation(AppMotion.standard, value: selectedTab == tab)

                Text(tab.title)
                    .font(.app(size: max(8, min(11, contentHeight * 0.25)), weight: selectedTab == tab ? .semibold : .regular))
                    .foregroundStyle(selectedTab == tab ? themeManager.accentForeground : themeManager.textSecondary.opacity(0.85))
                    .offset(x: 1)
                    .animation(AppMotion.quick, value: selectedTab == tab)
            }
            .frame(maxWidth: .infinity)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.9))
    }

    private func updateTabBarAppearance() {
        let appearance = UITabBarAppearance()

        if usesFloatingTabBar {
            appearance.configureWithTransparentBackground()
            appearance.backgroundColor = .clear
            appearance.shadowImage = UIImage()
            appearance.backgroundImage = UIImage()
            UITabBar.appearance().isHidden = true
        } else {
            if themeManager.liquidGlassEnabled || themeManager.useCustomBackground || themeManager.glassStyle != nil {
                appearance.configureWithTransparentBackground()
                appearance.backgroundColor = .clear
                appearance.shadowImage = UIImage()
                appearance.backgroundImage = UIImage()
            } else {
                appearance.configureWithOpaqueBackground()
            }
            UITabBar.appearance().isHidden = false
        }

        let selectedColor = UIColor(themeManager.accentForeground)
        appearance.stackedLayoutAppearance.selected.iconColor = selectedColor
        appearance.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: selectedColor]

        UITabBar.appearance().standardAppearance = appearance
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }

        let hidden = usesFloatingTabBar
        DispatchQueue.main.async {
            for bar in Self.liveTabBars() {
                bar.standardAppearance = appearance
                bar.scrollEdgeAppearance = appearance
                bar.isHidden = hidden
                bar.setNeedsLayout()
            }
        }
    }

    private static func liveTabBars() -> [UITabBar] {
        var bars: [UITabBar] = []
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if let bar = findTabBar(in: window.rootViewController), !bars.contains(where: { $0 === bar }) {
                    bars.append(bar)
                }
            }
        }
        return bars
    }

    private static func findTabBar(in controller: UIViewController?) -> UITabBar? {
        guard let controller else { return nil }
        if let tab = controller as? UITabBarController { return tab.tabBar }
        for child in controller.children {
            if let found = findTabBar(in: child) { return found }
        }
        return findTabBar(in: controller.presentedViewController)
    }
}

/// 模式 g：切换标签时，新内容自所选标签同侧轻微位移进入；.sign/.search 维持瞬时，减弱动态时跳过。
private struct TabContentEntrance: ViewModifier {
    let tab: TabEnum
    let selection: TabEnum

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offsetX: CGFloat = 0
    @State private var entranceOpacity: Double = 1

    private static let travelDistance: CGFloat = 14

    private func orderIndex(_ tab: TabEnum) -> Int {
        TabEnum.allCases.firstIndex(of: tab) ?? 0
    }

    func body(content: Content) -> some View {
        content
            .offset(x: offsetX)
            .opacity(entranceOpacity)
            .onChange(of: selection) { oldTab, newTab in
                guard newTab == tab else {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        offsetX = 0
                        entranceOpacity = 1
                    }
                    return
                }
                guard newTab != .sign, newTab != .search, !reduceMotion else { return }
                let direction: CGFloat = orderIndex(newTab) >= orderIndex(oldTab) ? 1 : -1
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    offsetX = Self.travelDistance * direction
                    entranceOpacity = 0
                }
                withAnimation(AppMotion.internalShift) {
                    offsetX = 0
                    entranceOpacity = 1
                }
            }
    }
}
