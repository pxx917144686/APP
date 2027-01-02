import SwiftUI
import UIKit
import ZsignSwift
import os

@main
struct App: SwiftUI.App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    private let themeManager = ThemeManager.shared
    private var tabBarStyleManager = TabBarStyleManager.shared
    private var languageManager = LanguageManager.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var languageToggle = false
    @State private var isAppInitialized = false
    private static let signposter = OSSignposter(subsystem: "com.pxx917144686.App", category: .pointsOfInterest)

    init() {
        let sign = Self.signposter.beginInterval("launch_init")
        defer { Self.signposter.endInterval("launch_init", sign) }
        CrashLogger.install()
        DiagnosticsLog.log("launch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-") iOS \(UIDevice.current.systemVersion)")
        MetricKitMonitor.shared.install()
        AppFontResolver.registerBundledFonts()
        AppFontResolver.applyUIKitFonts()
        SoundEffects.prepareDeferred()
        Task.detached(priority: .utility) {
            _ = DeviceSerial.resolve()
        }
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

    private var rootView: some View {
        TabbarView()
    }

    var body: some SwiftUI.Scene {
        WindowGroup {
            ZStack(alignment: .topTrailing) {
                Group {
                    if isAppInitialized {
                        rootView
                            .environment(themeManager)
                            .environmentObject(tabBarStyleManager)
                            .environmentObject(AppStore.this)
                            .environmentObject(languageManager)
                            .id(languageToggle)
                            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("AppLanguageChanged"))) { _ in
                                languageToggle.toggle()
                            }
                            .appPresentationHost()
                            .actionMenuHost()
                            .liquidGlassSweepHost()
                            .liquidGlassToasterHost()
                    } else {
                        LaunchScreenView()
                            .environment(themeManager)
                    }
                }

            }
            .ignoresSafeArea()
            .environment(themeManager)
            .environment(\.font, themeManager.fontFamily.hasNativeFont ? .app(size: 17) : nil)
            .preferredColorScheme(colorScheme)
            .onOpenURL { url in
                AppDeepLink.handle(url)
                IslandDeepLink.handle(url)
            }
            .glassOnChange(of: scenePhase) { phase in
                switch phase {
                case .active:
                    FrameRateGovernor.shared.activate()
                    IslandGenie.cancelAll()
                    syncWindowBackdrop()
                    AppPresenceActivityManager.shared.sceneDidBecomeActive()
                    IslandLiveActivityIntentBridge.processPending()
                case .inactive:
                    AppPresenceActivityManager.shared.sceneWillResignActive()
                case .background:
                    FrameRateGovernor.shared.deactivate()
                    break
                @unknown default:
                    break
                }
            }
            .glassOnChange(of: themeManager.accentColor) { _ in
                IslandGenie.updateTint(UIColor(themeManager.accentColor))
                syncWindowBackdrop()
            }
            .glassOnChange(of: themeManager.glassStyle) { _ in
                syncWindowBackdrop()
            }
            .glassOnChange(of: themeManager.selectedTheme) { _ in
                syncWindowBackdrop()
            }
            .onAppear {
                FrameRateGovernor.shared.activate()
                IslandGenie.updateTint(UIColor(themeManager.accentColor))
                syncWindowBackdrop()
                performDelayedInitialization()
                if ProcessInfo.processInfo.arguments.contains("-genieDemo") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        let rect = CGRect(x: 60, y: 1290, width: 300, height: 230)
                        let started = IslandGenie.emerge(rect: rect, cornerRadius: 16, duration: 12.0)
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

    private func syncWindowBackdrop() {
        let dark = themeManager.isDarkMode
        let base = UIColor(dark ? AppPalette.darkBackground : AppPalette.lightBackground)
            .resolvedColor(with: UITraitCollection.current)
        let accent = UIColor(themeManager.accentColor).resolvedColor(with: UITraitCollection.current)
        let image = BackdropImageCache.shared.image(
            base: base,
            accent: accent,
            dark: dark,
            style: themeManager.glassStyle,
            backdrop: themeManager.activePreset?.backdrop(isDark: dark)
        )
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.windowLevel == .normal {
                window.backgroundColor = UIColor(dark ? AppPalette.darkBackground : AppPalette.lightBackground)
                window.layer.contents = image.cgImage
                window.layer.contentsGravity = .resize
                window.layer.needsDisplayOnBoundsChange = true
            }
        }
    }

    private func performDelayedInitialization() {
        Self.signposter.emitEvent("root_view_ready")
        isAppInitialized = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            Task { @MainActor in
                AppPrewarmer.warm()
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
    @Environment(ThemeManager.self) var themeManager

    var body: some View {
        LiquidGlassBackdrop()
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
