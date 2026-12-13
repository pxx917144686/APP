import SwiftUI
import UIKit
import ZsignSwift

@main
struct App: SwiftUI.App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var themeManager = ThemeManager.shared
    private var tabBarStyleManager = TabBarStyleManager.shared
    private var languageManager = LanguageManager.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var languageToggle = false
    @State private var isAppInitialized = false

    init() {
        CrashLogger.install()
        DiagnosticsLog.log("launch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-") iOS \(UIDevice.current.systemVersion)")
        MetricKitMonitor.shared.install()
        AppFontResolver.registerBundledFonts()
        AppFontResolver.applyUIKitFonts()
        #if ORDERFILE_COLLECT
        StartupOrderRecorder.install()
        #endif
        SoundEffects.prepareDeferred()
        _ = DeviceSerial.resolve()
        #if DEBUG
        Self.runP12SelfTestIfNeeded()
        #endif
    }

    #if DEBUG
    private static func runP12SelfTestIfNeeded() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let probe = docs.appendingPathComponent("debug-cert.p12")
        guard let data = try? Data(contentsOf: probe) else { return }
        let result = Zsign.certificateDERWithError(p12Data: data, password: "1")
        CertImportLog.add("SELFTEST \(data.count) bytes -> " +
                          (result.data == nil ? "nil (\(result.error))" : "\(result.data!.count) bytes"))
    }
    #endif

    @ViewBuilder
    private var rootView: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiCheckPurchased") {
            DebugPurchasedCheckView()
        } else if ProcessInfo.processInfo.arguments.contains("-uiCheckLegacy") {
            DebugLegacyPurchasedCheckView()
        } else {
            TabbarView()
        }
        #else
        TabbarView()
        #endif
    }

    var body: some SwiftUI.Scene {
        WindowGroup {
            Group {
                if isAppInitialized {
                    rootView
                        .environmentObject(themeManager)
                        .environmentObject(tabBarStyleManager)
                        .environmentObject(AppStore.this)
                        .environmentObject(languageManager)
                        .id(languageToggle)
                        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("AppLanguageChanged"))) { _ in
                            languageToggle.toggle()
                        }
                        .appPresentationHost()
                        .actionMenuHost()
                } else {
                    LaunchScreenView()
                        .environmentObject(themeManager)
                }
            }
            .environmentObject(themeManager)
            .environment(\.font, themeManager.fontFamily.hasNativeFont ? .app(size: 17) : nil)
            .preferredColorScheme(colorScheme)
            .onOpenURL { url in
                AppDeepLink.handle(url)
                IslandDeepLink.handle(url)
            }
            .glassOnChange(of: scenePhase) { phase in
                switch phase {
                case .active:
                    IslandGenie.cancelAll()
                    AppPresenceActivityManager.shared.sceneDidBecomeActive()
                    IslandLiveActivityIntentBridge.processPending()
                case .inactive:
                    AppPresenceActivityManager.shared.sceneWillResignActive()
                case .background:
                    break
                @unknown default:
                    break
                }
            }
            .glassOnChange(of: themeManager.accentColor) { _ in
                IslandGenie.updateTint(UIColor(themeManager.accentColor))
            }
            .onAppear {
                IslandGenie.updateTint(UIColor(themeManager.accentColor))
                performDelayedInitialization()
                if ProcessInfo.processInfo.arguments.contains("-genieDemo") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        let rect = CGRect(x: 60, y: 1290, width: 300, height: 230)
                        let started = IslandGenie.emerge(rect: rect, cornerRadius: 14, duration: 12.0)
                        NSLog("[genieDemo] emerge started=\(started)")
                    }
                }
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-CGAutoSelfTest") {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 1.0) {
                        CrashGuard.runSelfTestSuiteAndWrite()
                    }
                }
                #endif
            }
        }
    }

    private var colorScheme: ColorScheme {
        switch themeManager.selectedTheme {
        case .light: return .light
        case .dark: return .dark
        }
    }

    private func performDelayedInitialization() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            isAppInitialized = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Task { @MainActor in
                AppPrewarmer.warm()
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            Task { @MainActor in
                _ = UnifiedDownloadManager.shared
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            Task { @MainActor in
                await UpdateChecker.shared.autoCheckIfNeeded()
            }
        }

    }
}

struct LaunchScreenView: View {
    @EnvironmentObject var themeManager: ThemeManager

    private var baseColor: Color {
        themeManager.useCustomBackground
            ? themeManager.customBackgroundColor
            : (themeManager.isDarkMode ? AppPalette.darkBackground : AppPalette.lightBackground)
    }

    var body: some View {
        ZStack {
            baseColor
                .ignoresSafeArea()

            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 100, height: 100)
                .cornerRadius(24)
        }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {
    var backgroundSessionCompletionHandler: (() -> Void)?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        AppCache.configure()
        AppImagePipeline.install()
        IslandGenie.warmUp()
        IslandLiveActivityIntentBridge.install()
        Task { @MainActor in
            AnalyticsManager.shared.addProvider(ConsoleAnalyticsProvider())
        }
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        self.backgroundSessionCompletionHandler = completionHandler

        let _ = AppStoreDownloadManager.shared
    }
}
