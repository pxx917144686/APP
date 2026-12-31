import SwiftUI
import Combine
import Foundation
import Network
import NIOSSL

let installServerHost = "localhost.flarestore.vip"

#if canImport(UIKit)
import UIKit
import SafariServices
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(Vapor)
import Vapor
#endif

public struct AppInfo {
    public let name: String
    public let version: String
    public let bundleIdentifier: String
    public let path: String
    public let localPath: String?

    public init(name: String, version: String, bundleIdentifier: String, path: String, localPath: String? = nil) {
        self.name = name
        self.version = version
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.localPath = localPath
    }

    public var bundleId: String {
        return bundleIdentifier
    }
}

@MainActor
class GlobalInstallationManager: ObservableObject, @unchecked Sendable {
    static let shared = GlobalInstallationManager()
    @Published var isAnyInstalling = false
    @Published var currentInstallingRequestId: UUID? = nil

    private init() {}

    func startInstallation(for requestId: UUID, title: String = "") -> Bool {
        guard !isAnyInstalling else { return false }
        isAnyInstalling = true
        currentInstallingRequestId = requestId
        InstallActivityManager.shared.start(
            key: IslandTaskKey.install(requestId),
            title: title.isEmpty ? "install".localized : title,
            step: "install_stage_preparing".localized
        )
        return true
    }

    func updateInstallationStep(for requestId: UUID, step: String) {
        InstallActivityManager.shared.update(key: IslandTaskKey.install(requestId), step: step)
    }

    func finishInstallation() {
        let pending = currentInstallingRequestId
        isAnyInstalling = false
        currentInstallingRequestId = nil
        if let pending {
            InstallActivityManager.shared.finish(
                key: IslandTaskKey.install(pending),
                detail: "install_handed_off".localized
            )
        }
    }

    func finishInstallation(for requestId: UUID) {
        if currentInstallingRequestId == requestId || currentInstallingRequestId == nil {
            isAnyInstalling = false
            currentInstallingRequestId = nil
            InstallActivityManager.shared.finish(
                key: IslandTaskKey.install(requestId),
                detail: "install_handed_off".localized
            )
        }
    }

    func failInstallation(for requestId: UUID, reason: String) {
        if currentInstallingRequestId == requestId || currentInstallingRequestId == nil {
            isAnyInstalling = false
            currentInstallingRequestId = nil
        }
        InstallActivityManager.shared.fail(
            key: IslandTaskKey.install(requestId),
            reason: reason
        )
    }
}

@MainActor
class HTTPServerManager: ObservableObject, @unchecked Sendable {
    static let shared = HTTPServerManager()
    private var activeServers: [UUID: SimpleHTTPServer] = [:]
    private var localServers: [UUID: LocalInstallServer] = [:]

    private init() {}

    func allocatePort() -> Int {
        var used = Set(activeServers.values.map { $0.port })
        for server in localServers.values {
            used.insert(Int(server.port))
        }
        return SimpleHTTPServer.randomPort(excluding: used)
    }

    func startServer(for requestId: UUID, port: Int, host: String, ipaPath: String, appInfo: AppInfo) {
        stopServer(for: requestId)
        let server = SimpleHTTPServer(port: port, host: host, ipaPath: ipaPath, appInfo: appInfo)
        server.start()
        activeServers[requestId] = server
        InstallHeartbeat.shared.start(for: 600)
    }

    func storeLocalServer(_ server: LocalInstallServer, for requestId: UUID) {
        stopServer(for: requestId)
        localServers[requestId] = server
        InstallHeartbeat.shared.start(for: 600)
    }

    func stopServer(for requestId: UUID) {
        if let server = activeServers[requestId] {
            server.stop()
            activeServers.removeValue(forKey: requestId)
        }
        if let server = localServers.removeValue(forKey: requestId) {
            server.stop()
        }
        if activeServers.isEmpty && localServers.isEmpty {
            InstallHeartbeat.shared.stop()
        }
    }

    func stopAllServers() {
        for server in activeServers.values {
            server.stop()
        }
        activeServers.removeAll()
        for server in localServers.values {
            server.stop()
        }
        localServers.removeAll()
        InstallHeartbeat.shared.stop()
    }

    func plistData(for requestId: UUID) -> Data? {
        activeServers[requestId]?.generatePlistData()
    }
}

#if canImport(AVFoundation)
final class InstallHeartbeat {
    static let shared = InstallHeartbeat()
    private var player: AVAudioPlayer?
    private var stopWorkItem: DispatchWorkItem?

    private init() {}

    func start(for seconds: TimeInterval) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? session.setActive(true)

            if self.player == nil, let data = Self.silentWAV() {
                self.player = try? AVAudioPlayer(data: data)
                self.player?.numberOfLoops = -1
                self.player?.volume = 0
            }
            self.player?.play()

            self.stopWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.stop() }
            self.stopWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.stopWorkItem?.cancel()
            self.stopWorkItem = nil
            self.player?.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private static func silentWAV() -> Data? {
        let sampleRate: UInt32 = 8000
        let dataSize = Int(sampleRate) * 2
        var data = Data()

        func appendUInt32(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ value: UInt16) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        appendUInt32(UInt32(36 + dataSize))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        appendUInt32(16)
        appendUInt16(1)
        appendUInt16(1)
        appendUInt32(sampleRate)
        appendUInt32(sampleRate * 2)
        appendUInt16(2)
        appendUInt16(16)
        data.append(contentsOf: Array("data".utf8))
        appendUInt32(UInt32(dataSize))
        data.append(Data(count: dataSize))
        return data
    }
}
#endif

#if canImport(UIKit)
struct SafariWebView: UIViewControllerRepresentable {
    let url: URL
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?

    init(url: URL, isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil) {
        self.url = url
        self._isPresented = isPresented
        self.onDismiss = onDismiss
    }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        config.barCollapsingEnabled = true

        let safariVC = SFSafariViewController(url: url, configuration: config)
        safariVC.delegate = context.coordinator

        return safariVC
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let parent: SafariWebView

        init(_ parent: SafariWebView) {
            self.parent = parent
        }

        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            parent.isPresented = false
            parent.onDismiss?()
        }

        func safariViewController(_ controller: SFSafariViewController, didCompleteInitialLoad didLoadSuccessfully: Bool) {
            if didLoadSuccessfully {
            } else {
            }
        }
    }
}
#endif

public enum PackageInstallationError: Error, LocalizedError {
    case invalidIPAFile
    case installationFailed(String)
    case networkError
    case timeoutError

    public var errorDescription: String? {
        switch self {
        case .invalidIPAFile:
            return "invalid_ipa_file".localized
        case .installationFailed(let reason):
            return String(format: "install_failed_with_reason".localized, reason)
        case .networkError:
            return "network_error".localized
        case .timeoutError:
            return "install_timeout".localized
        }
    }
}

#if canImport(Vapor)
struct CORSMiddleware: Middleware {
    func respond(to request: Request, chainingTo next: Responder) -> EventLoopFuture<Response> {
        return next.respond(to: request).map { response in
            response.headers.add(name: "Access-Control-Allow-Origin", value: "*")
            response.headers.add(name: "Access-Control-Allow-Methods", value: "GET, POST, OPTIONS")
            response.headers.add(name: "Access-Control-Allow-Headers", value: "Content-Type, Authorization")
            return response
        }
    }
}
#endif

#if canImport(Vapor)
class SimpleHTTPServer: NSObject, @unchecked Sendable {
    public let port: Int
    private let host: String
    private let ipaPath: String
    private let appInfo: AppInfo
    private var app: Application?
    private var isRunning = false
    private var stopRequested = false
    private let stateLock = UnfairLock()
    private let serverQueue = DispatchQueue(label: "simple.server.queue", qos: .userInitiated)
    private var plistData: Data?
    private var plistFileName: String?

    static func randomPort(excluding used: Set<Int> = []) -> Int {
        for _ in 0..<64 {
            let candidate = Int.random(in: 4000...8000)
            if !used.contains(candidate) { return candidate }
        }
        return Int.random(in: 4000...8000)
    }

    init(port: Int, host: String, ipaPath: String, appInfo: AppInfo) {
        self.port = port
        self.host = host
        self.ipaPath = ipaPath
        self.appInfo = appInfo
        super.init()
    }

    func start() {
        let shouldStart: Bool = stateLock.withLock {
            guard !isRunning else { return false }
            stopRequested = false
            isRunning = true
            return true
        }
        guard shouldStart else { return }

        serverQueue.async { [weak self] in
            Task { @MainActor in
                await self?.startSimpleServer()
            }
        }
    }

    private func startSimpleServer() async {
        do {
            let config = Environment(name: "development", arguments: ["serve"])
            let created = try await Application.make(config)
            let shouldStop: Bool = stateLock.withLock {
                if stopRequested { return true }
                app = created
                return false
            }
            if shouldStop {
                DispatchQueue.global(qos: .utility).async { created.shutdown() }
                return
            }

            stateLock.withLock { app }?.http.server.configuration.port = port
            stateLock.withLock { app }?.http.server.configuration.hostname = "0.0.0.0"
            stateLock.withLock { app }?.http.server.configuration.address = .hostname("0.0.0.0", port: port)
            stateLock.withLock { app }?.http.server.configuration.tcpNoDelay = true
            stateLock.withLock { app }?.http.server.configuration.requestDecompression = .enabled
            stateLock.withLock { app }?.http.server.configuration.responseCompression = .enabled
            stateLock.withLock { app }?.threadPool = .init(numberOfThreads: 2)
            stateLock.withLock { app }?.middleware.use(CORSMiddleware())

            guard let resourceURL = Bundle.main.resourceURL else {
                InstallLog.shared.add("install server failed: resource directory missing")
                shutdownCreatedApp()
                return
            }
            let installDirectory = resourceURL.appendingPathComponent("InstallServer", isDirectory: true)
            let certPath = Bundle.main.path(forResource: "server", ofType: "pem")
                ?? installDirectory.appendingPathComponent("server.pem").path
            let keyPath = Bundle.main.path(forResource: "server", ofType: "key")
                ?? installDirectory.appendingPathComponent("server.key").path
            guard FileManager.default.fileExists(atPath: certPath),
                  FileManager.default.fileExists(atPath: keyPath),
                  let chain = try? NIOSSLCertificate.fromPEMFile(certPath),
                  !chain.isEmpty,
                  let privateKey = try? NIOSSLPrivateKey(file: keyPath, format: .pem)
            else {
                InstallLog.shared.add("install server failed: TLS certificate missing")
                shutdownCreatedApp()
                return
            }
            stateLock.withLock { app }?.http.server.configuration.tlsConfiguration = TLSConfiguration.makeServerConfiguration(
                certificateChain: chain.map { .certificate($0) },
                privateKey: .privateKey(privateKey)
            )

            setupSimpleRoutes()

            stateLock.withLock { isRunning = !stopRequested }
            InstallLog.shared.add("install server listening 0.0.0.0:\(port)")
            try await app?.execute()
            stateLock.withLock { isRunning = false }

        } catch {
            InstallLog.shared.add("install server failed: \(error.localizedDescription)")
            stateLock.withLock { isRunning = false }
        }
    }

    private func setupSimpleRoutes() {
        guard let app = stateLock.withLock({ app }) else { return }

        app.get("health") { req -> String in
            return "OK"
        }

        app.get("ipa", ":filename") { [weak self] req async throws -> Response in
            guard let self = self,
                  let filename = req.parameters.get("filename"),
                  filename == self.appInfo.bundleIdentifier else {
                return Response(status: .notFound)
            }
            guard FileManager.default.fileExists(atPath: self.ipaPath) else {
                return Response(status: .notFound)
            }

            return try await req.fileio.asyncStreamFile(at: self.ipaPath)
        }

        app.get(":filename") { [weak self] req async throws -> Response in
            guard let self = self,
                  let filename = req.parameters.get("filename"),
                  filename == "\(self.appInfo.bundleIdentifier).ipa" else {
                return Response(status: .notFound)
            }

            let shouldSign = req.query["sign"] == "1"

            let path: String
            if shouldSign {
                path = (try? self.signIPAIfNeeded()) ?? self.ipaPath
            } else {
                path = self.ipaPath
            }

            guard FileManager.default.fileExists(atPath: path) else {
                return Response(status: .notFound)
            }

            return try await req.fileio.asyncStreamFile(at: path)
        }

        app.get("plist", ":filename") { [weak self] req -> Response in
            guard let self = self,
                  let filename = req.parameters.get("filename"),
                  filename == self.appInfo.bundleIdentifier else {
                return Response(status: .notFound)
            }

            let plistData = self.generatePlistData()
            let response = Response(status: .ok)
            response.headers.add(name: "Content-Type", value: "application/xml")
            response.headers.add(name: "Access-Control-Allow-Origin", value: "*")
            response.headers.add(name: "Cache-Control", value: "no-cache")
            response.body = .init(data: plistData)

            return response
        }

        app.get("i", ":encodedPath") { [weak self] req -> Response in
            guard let self = self,
                  let encodedPath = req.parameters.get("encodedPath") else {
                return Response(status: .notFound)
            }

            guard let decodedData = Data(base64Encoded: encodedPath.replacingOccurrences(of: ".plist", with: "")),
                  String(data: decodedData, encoding: .utf8) != nil else {
                return Response(status: .notFound)
            }

            let response = Response(status: .ok)
            response.headers.add(name: "Content-Type", value: "application/xml")
            response.headers.add(name: "Access-Control-Allow-Origin", value: "*")
            response.headers.add(name: "Cache-Control", value: "no-cache")
            response.body = .init(data: self.generatePlistData())

            return response
        }

        app.get("install") { [weak self] req -> Response in
            guard let self = self else {
                return Response(status: .internalServerError)
            }

            let localManifestURL = "https://\(installServerHost):\(self.port)/plist/\(self.appInfo.bundleIdentifier)"
            let localInstallURL = "itms-services://?action=download-manifest&url=\(queryEncoded(localManifestURL))"

            // Translations are embedded into inline JS; every one of them goes through
            // jsText/jsHTML so an apostrophe (fr "l'installation", ca "S'està") can't
            // turn the script into a syntax error and silently kill auto-install.
            let statusStarting = jsHTML("<span class=\"loading\"></span>", "install_starting".localized)
            let statusAutoStarted = jsHTML("<span class=\"success\">", "install_auto_started".localized, "</span>")
            let statusSuccessDesc = jsHTML("<span class=\"success\">✅ ", "install_success_desc".localized, "</span>")
            let statusStartFailed = jsHTML("<span class=\"error\">❌ ", "install_start_failed".localized, "</span>")
            let statusManualTriggering = jsHTML("<span class=\"loading\"></span>", "install_manual_triggering".localized)
            let statusManualStarted = jsHTML("<span class=\"success\">", "install_manual_started".localized, "</span>")
            let statusManualFailedPrefix = jsText("<span class=\"error\">" + htmlEscaped("install_manual_failed".localized))
            let textInstalling = jsText("installing".localized)
            let textRetryInstall = jsText("retry_install".localized)
            let doneBodyHTML = "<div class=\"container fade-in\" style=\"text-align: center; padding: 50px; color: white;\">"
                + "<div class=\"app-icon\">✅</div><h1>" + htmlEscaped("install_success".localized)
                + "</h1><p>" + htmlEscaped("install_success_desc".localized)
                + "</p><p style=\"font-size: 12px; opacity: 0.6;\">" + htmlEscaped("install_contact_author".localized)
                + "</p></div>"
            let doneBody = jsText(doneBodyHTML)

            let installPage = """
            <!DOCTYPE html>
            <html>
            <head>
                <meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1">
                <title>\(htmlEscaped(String(format: "installing_app".localized, self.appInfo.name)))</title>
                <style>
                    * {
                        box-sizing: border-box;
                    }
                    body {
                        font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
                        margin: 0;
                        padding: 20px;
                        background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
                        color: white;
                        text-align: center;
                        min-height: 100vh;
                        display: flex;
                        flex-direction: column;
                        justify-content: center;
                        align-items: center;
                    }
                    .container {
                        background: rgba(255, 255, 255, 0.1);
                        padding: 30px;
                        border-radius: 20px;
                        backdrop-filter: blur(10px);
                        max-width: 400px;
                        width: 100%;
                        box-shadow: 0 8px 32px rgba(0, 0, 0, 0.1);
                    }
                    .app-icon {
                        width: 80px;
                        height: 80px;
                        background: #007AFF;
                        border-radius: 16px;
                        margin: 0 auto 20px;
                        display: flex;
                        align-items: center;
                        justify-content: center;
                        font-size: 40px;
                        box-shadow: 0 4px 16px rgba(0, 122, 255, 0.3);
                    }
                    .app-info {
                        margin-bottom: 20px;
                    }
                    .app-name {
                        font-size: 24px;
                        font-weight: 600;
                        margin: 0 0 8px 0;
                    }
                    .app-version {
                        font-size: 16px;
                        opacity: 0.8;
                        margin: 0 0 4px 0;
                    }
                    .app-bundle {
                        font-size: 12px;
                        opacity: 0.6;
                        margin: 0;
                    }
                    .status {
                        margin-top: 20px;
                        font-size: 16px;
                        opacity: 0.9;
                        min-height: 24px;
                    }
                    .loading {
                        display: inline-block;
                        width: 20px;
                        height: 20px;
                        border: 3px solid rgba(255,255,255,.3);
                        border-radius: 50%;
                        border-top-color: #fff;
                        animation: spin 1s ease-in-out infinite;
                        margin-right: 10px;
                    }
                    .success {
                        color: #4CAF50;
                    }
                    .error {
                        color: #f44336;
                    }
                    .manual-install {
                        margin-top: 20px;
                        padding: 15px;
                        background: rgba(255, 255, 255, 0.1);
                        border-radius: 10px;
                        font-size: 14px;
                    }
                    .install-button {
                        background: #007AFF;
                        color: white;
                        border: none;
                        padding: 12px 24px;
                        border-radius: 8px;
                        font-size: 16px;
                        font-weight: 600;
                        cursor: pointer;
                        margin-top: 10px;
                        transition: background 0.3s;
                    }
                    .install-button:hover {
                        background: #0056CC;
                    }
                    .install-button:disabled {
                        background: #666;
                        cursor: not-allowed;
                    }
                    @keyframes spin {
                        to { transform: rotate(360deg); }
                    }
                    @keyframes fadeIn {
                        from { opacity: 0; transform: translateY(20px); }
                        to { opacity: 1; transform: translateY(0); }
                    }
                    .fade-in {
                        animation: fadeIn 0.5s ease-out;
                    }
                </style>
            </head>
            <body>
                <div class="container fade-in">
                    <div class="app-icon">📱</div>
                    <div class="app-info">
                        <h1 class="app-name">\(htmlEscaped(self.appInfo.name))</h1>
                        <p class="app-version">\(htmlEscaped(String(format: "version_x".localized, self.appInfo.version)))</p>
                        <p class="app-bundle">\(htmlEscaped(self.appInfo.bundleIdentifier))</p>
                    </div>

                    <div class="status" id="status">
                        <span class="loading"></span>\(htmlEscaped("install_starting".localized))
                    </div>

                    <div class="manual-install" id="manualInstall" style="display: none;">
                        <p>\(htmlEscaped("install_manual_hint".localized))</p>
                        <button class="install-button" id="manualButton" onclick="manualInstall()">
                            \(htmlEscaped("manual_install".localized))
                        </button>
                    </div>
                </div>

                <script>
                    let manifestURL = '';
                    let itmsURL = '';
                    let isInstalling = false;
                    let installSuccess = false;

                    window.onload = function() {
                        console.log('页面加载完成，开始自动安装...');
                        initializeInstallation();
                    };

                    function initializeInstallation() {
                        manifestURL = '\(localManifestURL)';
                        itmsURL = '\(localInstallURL)';

                        console.log('Manifest URL:', manifestURL);
                        console.log('ITMS URL:', itmsURL);

                        setTimeout(function() {
                            autoInstall();
                        }, 1000);
                    }

                    function autoInstall() {
                        if (isInstalling || installSuccess) {
                            console.log('安装正在进行中或已成功，跳过重复调用');
                            return;
                        }

                        const status = document.getElementById('status');
                        const manualInstall = document.getElementById('manualInstall');

                        isInstalling = true;
                        status.innerHTML = \(statusStarting);

                        console.log('开始安装尝试');

                        try {
                            window.location.href = itmsURL;
                            status.innerHTML = \(statusAutoStarted);
                            installSuccess = true;

                            console.log('安装程序启动成功');

                            setTimeout(function() {
                                if (installSuccess) {
                                    status.innerHTML = \(statusSuccessDesc);
                                    document.body.innerHTML = \(doneBody);
                                }
                            }, 3000);

                        } catch (error) {
                            console.error('安装失败:', error);
                            status.innerHTML = \(statusStartFailed);
                            manualInstall.style.display = 'block';
                            isInstalling = false;
                        }
                    }

                    function manualInstall() {
                        if (isInstalling || installSuccess) {
                            console.log('安装正在进行中或已成功，忽略手动安装');
                            return;
                        }

                        const button = document.getElementById('manualButton');
                        const status = document.getElementById('status');

                        button.disabled = true;
                        button.textContent = \(textInstalling);
                        status.innerHTML = \(statusManualTriggering);
                        isInstalling = true;

                        try {
                            window.location.href = itmsURL;
                            status.innerHTML = \(statusManualStarted);
                            installSuccess = true;
                        } catch (error) {
                            status.innerHTML = \(statusManualFailedPrefix) + error.message + '</span>';
                            button.disabled = false;
                            button.textContent = \(textRetryInstall);
                            isInstalling = false;
                        }
                    }
                </script>
            </body>
            </html>
            """
            let response = Response(status: .ok)
            response.headers.add(name: "Content-Type", value: "text/html")
            response.body = .init(string: installPage)

            return response
        }

        app.get("icon", "display") { [weak self] req -> Response in
            guard let self = self else {
                return Response(status: .internalServerError)
            }

            let iconData = self.getDefaultIconData()
            let response = Response(status: .ok)
            response.headers.add(name: "Content-Type", value: "image/png")
            response.headers.add(name: "Access-Control-Allow-Origin", value: "*")
            response.headers.add(name: "Cache-Control", value: "no-cache")
            response.body = .init(data: iconData)

            return response
        }

        app.get("icon", "fullsize") { [weak self] req -> Response in
            guard let self = self else {
                return Response(status: .internalServerError)
            }

            let iconData = self.getDefaultIconData()
            let response = Response(status: .ok)
            response.headers.add(name: "Content-Type", value: "image/png")
            response.headers.add(name: "Access-Control-Allow-Origin", value: "*")
            response.headers.add(name: "Cache-Control", value: "no-cache")
            response.body = .init(data: iconData)

            return response
        }

    }

    func stop() {
        let created: Application? = stateLock.withLock {
            stopRequested = true
            isRunning = false
            let current = app
            app = nil
            return current
        }
        serverQueue.async {
            created?.shutdown()
        }
    }

    private func shutdownCreatedApp() {
        let created: Application? = stateLock.withLock {
            isRunning = false
            let current = app
            app = nil
            return current
        }
        serverQueue.async {
            created?.shutdown()
        }
    }

    func setPlistData(_ data: Data, fileName: String) {
        self.plistData = data
        self.plistFileName = fileName
    }

    func generatePlistData() -> Data {
        let ipaURL = "https://\(installServerHost):\(port)/\(appInfo.bundleIdentifier).ipa?sign=1"

        let plistContent: [String: Any] = [
            "items": [[
                "assets": [
                    [
                        "kind": "software-package",
                        "url": ipaURL
                    ]
                ],
                "metadata": [
                    "bundle-identifier": appInfo.bundleIdentifier,
                    "bundle-version": appInfo.version,
                    "kind": "software",
                    "title": appInfo.name
                ]
            ]]
        ]

        guard let plistData = try? PropertyListSerialization.data(
            fromPropertyList: plistContent,
            format: .xml,
            options: .zero
        ) else {
            return Data()
        }

        return plistData
    }

    private func signIPAIfNeeded() throws -> String {
        return ipaPath
    }

    private func getDisplayImageURL() -> String {
        return "https://\(installServerHost):\(port)/icon/display"
    }

    private func getFullSizeImageURL() -> String {
        return "https://\(installServerHost):\(port)/icon/fullsize"
    }

    private func getDefaultIconData() -> Data {
        #if canImport(UIKit)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 57, height: 57))
        let image = renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 57, height: 57))
        }
        return image.pngData() ?? Data()
        #else

        let pngData = Data([
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
            0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
            0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0x0F, 0x00, 0x00,
            0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
            0x42, 0x60, 0x82
        ])
        return pngData
        #endif
    }
}
#endif

enum DownloadSheet: Identifiable {
    case details(DownloadRequest)
    case decryptedFiles
    case decryptTool

    var id: String {
        switch self {
        case .details(let request):
            return "details-\(request.id.uuidString)"
        case .decryptedFiles:
            return "decrypted-files"
        case .decryptTool:
            return "decrypt-tool"
        }
    }
}

struct DownloadView: SwiftUI.View {
    @StateObject private var vm: UnifiedDownloadManager = UnifiedDownloadManager.shared
    @State private var showSafariWebView = false
    @State private var safariURL: URL? = nil
    @State private var showThemeSelector = false
    @State private var showFloatingDecryptMenu = false
    @State private var scrollTracker = ScrollVelocityTracker()
    @State private var decryptedCount = 0
    @State private var activeSheet: DownloadSheet?
    @State private var pendingShare: URL?
    @State private var pendingDelete: DownloadRequest?
    @State private var expandedRequestIDs: Set<UUID> = []
    @ObservedObject private var taskFocus = IslandTaskFocusCenter.shared
    @State private var focusedRequestID: UUID?

    @SwiftUI.Environment(ThemeManager.self) var themeManager
    @EnvironmentObject private var globalInstallManager: GlobalInstallationManager
    @EnvironmentObject private var tabBarStyleManager: TabBarStyleManager

    @StateObject private var decryptCoordinator = DecryptCoordinator.shared

    var body: some SwiftUI.View {
        ZStack {
            LiquidGlassBackdrop()
                .environment(themeManager)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                downloadManagementSegmentView
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                GlassNavigationHeader(
                    title: "",
                    trailing: {
                        GlassHeaderButton(
                            systemName: themeManager.selectedTheme == .light ? "sun.max.fill" : "moon.fill",
                            tint: themeManager.selectedTheme == .light ? ThemeManager.shared.statusWarning : .blue,
                            accessibilityLabel: "theme".localized,
                            action: {
                                SoundEffects.play(.sparkle)
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showThemeSelector.toggle()
                                }
                            }
                        )
                    }
                )
                .glassTopBackground()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .overlay(
            FloatingThemeSelector(isPresented: $showThemeSelector)
        )

        .onAppear {
            DiagnosticsLog.log("download appear req=\(vm.downloadRequests.count) sorted=\(vm.sortedDownloadRequests.count) active=\(vm.activeDownloads.count)")
            vm.syncDownloadStatus()
            refreshDecryptedCount()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            handleAppEnteredBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            handleAppBecameActive()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("DecryptedFilesChanged"))) { _ in
            refreshDecryptedCount()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenDecryptTool"))) { _ in
            activeSheet = .decryptTool
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("CloseDecryptSheet"))) { _ in
            activeSheet = nil
        }
        .environmentObject(GlobalInstallationManager.shared)
        .overlay {
            if showFloatingDecryptMenu {
                decryptFullScreenMenu
            }
        }
        .overlay(alignment: .bottomTrailing) {
            decryptedFilesButton
        }
        .sheet(item: $activeSheet, onDismiss: { handleSheetDismissed() }) { sheet in
            sheetContent(sheet)
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: DownloadSheet) -> some SwiftUI.View {
        switch sheet {
        case .details(let request):
            if let path = request.localFilePath {
                IPADetailsView(
                    ipaURL: URL(fileURLWithPath: path),
                    appName: request.package.name,
                    storeIconURL: TFIcon.resolvedURL(
                        storedURL: request.package.iconURL.flatMap { URL(string: $0) },
                        appID: request.identifier > 0 ? String(request.identifier) : nil
                    )
                )
                .environment(themeManager)
            }
        case .decryptedFiles:
            DecryptedFilesView()
                .environment(themeManager)
        case .decryptTool:
            NavigationStack {
                DecryptView()
                    .environment(themeManager)
                    .environmentObject(tabBarStyleManager)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("close".localized) {
                                activeSheet = nil
                            }
                        }
                    }
            }
        }
    }

    private func handleSheetDismissed() {
        refreshDecryptedCount()

        guard let url = pendingShare else { return }
        pendingShare = nil
        showThemeSelector = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            Self.presentShareSheet(for: url)
        }
    }

    private func presentShare(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        showThemeSelector = false

        if activeSheet != nil {
            pendingShare = url
            activeSheet = nil
            return
        }

        guard pendingDelete == nil else { return }

        Self.presentShareSheet(for: url)
    }

    private func presentSaveLocal(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard pendingDelete == nil else { return }
        showThemeSelector = false
        SoundEffects.play(.tap)
        FileActivityPresenter.shared.presentSaveToFiles(fileURL: url)
    }

    private func openDetails(for request: DownloadRequest) {
        guard request.localFilePath != nil else { return }
        SoundEffects.play(.knock)
        activeSheet = .details(request)
    }

    private func requestDelete(_ request: DownloadRequest) {
        if Self.decryptedOutputURLs(for: request).isEmpty {
            deleteDownload(request)
        } else {
            SoundEffects.play(.warning)
            pendingDelete = request
        }
    }

    private static func presentShareSheet(for url: URL) {
        SoundEffects.play(.swoosh)
        FileActivityPresenter.shared.presentShare(
            fileURL: url,
            subject: "share_ipa".localized
        )
    }

    private var decryptFullScreenMenu: some SwiftUI.View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                        showFloatingDecryptMenu = false
                    }
                }

            VStack(spacing: 0) {
                Spacer()

                HStack(spacing: Spacing.xl) {
                    decryptOptionCard(
                        title: "decrypted_files_title".localized,
                        badge: decryptedCount,
                        preview: { decryptedFilesPreview },
                        action: {
                            showFloatingDecryptMenu = false
                            activeSheet = .decryptedFiles
                        }
                    )

                    decryptOptionCard(
                        title: "tab_decrypt".localized,
                        badge: 0,
                        preview: { decryptToolPreview },
                        action: {
                            showFloatingDecryptMenu = false
                            activeSheet = .decryptTool
                        }
                    )
                }
                .padding(.horizontal, Spacing.lg)
                .padding(.bottom, 80)
            }
        }
        .transition(.opacity)
    }

    private func decryptOptionCard<Preview: SwiftUI.View>(title: String, badge: Int,
                                                          @ViewBuilder preview: () -> Preview,
                                                          action: @escaping () -> Void) -> some SwiftUI.View {
        Button {
            SoundEffects.play(.tap)
            InteractionTiming.perform { action() }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 10) {
                    preview()
                        .frame(width: 88, height: 60)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            themeManager.accentColor.opacity(0.16),
                                            themeManager.accentColor.opacity(0.05)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(themeManager.accentColor.opacity(0.22), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Text(title)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 14)
                .frame(width: 112)
                .background(
                    RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [themeManager.surfacePrimary, themeManager.surfaceSecondary],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    themeManager.accentColor,
                                    themeManager.accentColor.opacity(0.15)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2
                        )
                )

                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(
                            Capsule()
                                .fill(ThemeManager.shared.statusDanger)
                                .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1.5))
                        )
                        .offset(x: 6, y: -6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.96))
    }

    private var decryptedFilesPreview: some SwiftUI.View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(themeManager.accentColor.opacity(0.55))
                            .frame(width: 11, height: 11)
                        VStack(alignment: .leading, spacing: 2) {
                            Capsule()
                                .fill(themeManager.hairline(0.30))
                                .frame(width: 34 - CGFloat(index) * 7, height: 3)
                            Capsule()
                                .fill(themeManager.hairline(0.14))
                                .frame(width: 24 - CGFloat(index) * 5, height: 2)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.leading, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(ThemeManager.shared.statusSuccess)
                .background(Circle().fill(themeManager.backgroundPrimary).frame(width: 14, height: 14))
                .padding(.trailing, 6)
                .padding(.bottom, 5)
        }
    }

    private var decryptToolPreview: some SwiftUI.View {
        ZStack(alignment: .trailing) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(themeManager.accentColor.opacity(index == 3 ? 0.16 : 0.30))
                        .frame(width: index == 3 ? 26 : 40 - CGFloat(index) * 5, height: 3)
                }
            }
            .padding(.leading, 9)
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "lock.open.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(
                    Circle().fill(
                        LinearGradient(
                            colors: [
                                themeManager.accentColor,
                                themeManager.accentColor.opacity(0.65)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )
                .padding(.trailing, 7)
        }
    }

    private var decryptedFilesButton: some SwiftUI.View {
        Button {
            SoundEffects.play(.pop)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                showFloatingDecryptMenu.toggle()
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image("XcodeIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 54, height: 54)
                    .shadow(color: Color.black.opacity(0.28), radius: 10, y: 4)

                if decryptedCount > 0 {
                    Text(decryptedCount > 99 ? "99+" : "\(decryptedCount)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 19, minHeight: 19)
                        .background(
                            Capsule()
                                .fill(ThemeManager.shared.statusDanger)
                                .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1.5))
                        )
                        .offset(x: 5, y: -5)
                }
            }
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.94))
        .padding(.trailing, 20)
        .padding(.bottom, 68)
    }

    private func refreshDecryptedCount() {
        let folder = DecryptedFilesView.folderURL
        Task.detached(priority: .utility) {
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: nil
            )) ?? []
            let count = urls.filter { $0.pathExtension.lowercased() == "ipa" }.count
            await MainActor.run {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                    decryptedCount = count
                }
            }
        }
    }

    private func handleAppEnteredBackground() {
        vm.saveDownloadTasks()
    }

    private func handleAppBecameActive() {
        vm.syncDownloadStatus()
    }

    private func sendToSigning(_ url: URL) {
        SoundEffects.play(.pop)
        SigningHandoff.shared.send(url)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            TabRouter.shared.select(.sign)
        }
    }

    var downloadManagementSegmentView: some SwiftUI.View {
        ScrollViewReader { proxy in
        List {
            Group {
                if vm.downloadRequests.isEmpty {
                    emptyStateView
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .padding(.top, 40)
                } else {
                    ForEach(Array(vm.sortedDownloadRequests.enumerated()), id: \.element.id) { index, request in
                        DownloadCardView(
                            request: request,
                            expandedRequestIDs: $expandedRequestIDs,
                            isFocused: focusedRequestID == request.id,
                            onOpenDetails: { openDetails(for: request) },
                            onShare: { presentShare($0) },
                            onRequestDelete: { deleteDownload($0) },
                            deleteConfirmBinding: Binding(
                                get: { pendingDelete?.id == request.id },
                                set: { if !$0 { pendingDelete = nil } }
                            )
                        )
                        .animation(nil, value: scrollTracker.isFast)
                        .id(request.id)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if request.runtime.status == .completed,
                               let localFilePath = request.localFilePath,
                               FileManager.default.fileExists(atPath: localFilePath) {
                                Button {
                                    sendToSigning(URL(fileURLWithPath: localFilePath))
                                } label: {
                                    Label("decrypt_action_sign".localized, systemImage: "signature")
                                }
                                .tint(themeManager.accentColor)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !expandedRequestIDs.contains(request.id) {
                                if request.runtime.status == .completed,
                                   let localFilePath = request.localFilePath,
                                   FileManager.default.fileExists(atPath: localFilePath) {
                                    Button {
                                        presentShare(URL(fileURLWithPath: localFilePath))
                                    } label: {
                                        Label("share".localized, systemImage: "square.and.arrow.up")
                                    }
                                    .tint(.blue)

                                    Button {
                                        presentSaveLocal(URL(fileURLWithPath: localFilePath))
                                    } label: {
                                        Label("save".localized, systemImage: "folder.badge.plus")
                                    }
                                    .tint(ThemeManager.shared.statusSuccess)
                                }

                                Button {
                                    if Self.decryptedOutputURLs(for: request).isEmpty {
                                        IslandGenie.swallow(id: "download-\(request.id)", cornerRadius: 16, showsIsland: true)
                                        deleteDownload(request)
                                    } else {
                                        requestDelete(request)
                                    }
                                } label: {
                                    Label("delete".localized, systemImage: "trash")
                                }
                                .tint(ThemeManager.shared.statusDanger)
                            }
                        }
                    }
                }
            }
            .modifier(ScrollOffsetReporter(tracker: scrollTracker, space: "downloadScroll"))
        }
        .modifier(ScrollOffsetObserver(tracker: scrollTracker))
        .modifier(FastScrollEnvironment(tracker: scrollTracker))
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .coordinateSpace(name: "downloadScroll")
        .refreshable {
            vm.syncDownloadStatus()
            SoundEffects.play(.refresh)
        }
        .onChange(of: taskFocus.downloadID) { _, id in
            focusDownload(id, proxy: proxy)
        }
        .onAppear {
            focusDownload(taskFocus.downloadID, proxy: proxy)
        }
        }
    }

    private func focusDownload(_ id: UUID?, proxy: ScrollViewProxy) {
        guard let id else { return }
        taskFocus.downloadID = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                proxy.scrollTo(id, anchor: .center)
            }
            focusedRequestID = id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                if focusedRequestID == id {
                    focusedRequestID = nil
                }
            }
        }
    }

    private var emptyStateView: some SwiftUI.View {
        VStack(spacing: 18) {
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 100, height: 100)
                .cornerRadius(24)

            Text("no_downloads".localized)
                .font(.app(size: 20, weight: .semibold))
                .foregroundColor(themeManager.textPrimary)

            Button {
                guard let url = URL(string: "https://github.com/pxx917144686"),
                      UIApplication.shared.canOpenURL(url) else {
                    return
                }
                SoundEffects.play(.tap)
                UIApplication.shared.open(url)
            } label: {
                Text("view_source_code".localized)
                    .font(.app(size: 13, weight: .medium))
                    .foregroundColor(themeManager.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 32)
    }

    private static func decryptedOutputURLs(for request: DownloadRequest) -> [URL] {
        guard let path = request.localFilePath else { return [] }
        let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = documents.appendingPathComponent("Decrypted", isDirectory: true)
        return ["-decrypted.ipa", "-PARTIAL.ipa"].compactMap { suffix in
            let url = folder.appendingPathComponent(stem + suffix)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    private func deleteDownload(_ request: DownloadRequest) {
        SoundEffects.play(.swipe)
        IslandGenie.swallow(id: "download-\(request.id)", cornerRadius: 16, showsIsland: true)
        expandedRequestIDs.remove(request.id)

        if case .details(let current)? = activeSheet, current.id == request.id {
            activeSheet = nil
        }

        UnifiedDownloadManager.shared.deleteDownload(request: request)
        UnifiedDownloadManager.shared.saveDownloadTasks()

        let manager = FileManager.default
        if let localFilePath = request.localFilePath {
            try? manager.removeItem(atPath: localFilePath)
        }
        for url in Self.decryptedOutputURLs(for: request) {
            try? manager.removeItem(at: url)
        }

        refreshDecryptedCount()
        NotificationCenter.default.post(name: NSNotification.Name("ForceRefreshUI"), object: nil)
    }

}

struct DownloadCardView: SwiftUI.View {
    @ObservedObject var request: DownloadRequest
    @SwiftUI.Environment(\.colorScheme) private var colorScheme
    @SwiftUI.Environment(ThemeManager.self) var themeManager
    @Binding var expandedRequestIDs: Set<UUID>
    var isFocused: Bool = false
    var onOpenDetails: () -> Void = {}
    var onShare: (URL) -> Void = { _ in }
    var onRequestDelete: ((DownloadRequest) -> Void)? = nil
    var deleteConfirmBinding: Binding<Bool>? = nil

    @State private var isInstalling = false
    @State private var installationProgress: Double = 0.0
    @State private var installationMessage: String = ""
    @State private var installHandedOff = false

    @State private var isDecrypting = false
    @State private var decryptMessage: String?
    @State private var decryptedURL: URL?
    @State private var decryptTask: Task<Void, Never>?
    @State private var fileSizeText: String?
    @State private var decryptOutcome: DecryptConsoleOutcome = .idle
    @State private var isConsoleCollapsed = false
    @Namespace private var consoleMorphNS
    @State private var showConnectionsSheet = false
    @State private var showDiagnostics = false
    @State private var isGenieEmerging = false
    @State private var didStartGenieEmerge = false
    @StateObject private var decryptLog = DecryptLog()
    // Observation makes the decrypt button react when another card's task takes the coordinator.
    @ObservedObject private var decryptCoordinator = DecryptCoordinator.shared

    private var status: DownloadStatus {
        request.runtime.status
    }

    private var showsConsole: Bool {
        isDecrypting || !decryptLog.lines.isEmpty
    }

    private var localFileURL: URL? {
        guard status == DownloadStatus.completed,
              let path = request.localFilePath,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    private var isRowExpanded: Bool {
        showsConsole && !isConsoleCollapsed
    }

    private var cardContent: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 8) {
            topSection

            if shouldShowProgress {
                QuoteDownloadProgressView(
                    metrics: request.runtime.metrics,
                    status: status,
                    error: request.runtime.error,
                    accentColor: themeManager.accentColor,
                    samples: request.runtime.speedSamples,
                    onOpenDetails: onOpenDetails,
                    onDiagnostics: { showDiagnostics = true }
                )

                connectionRow
            }

            if status == DownloadStatus.completed {
                if !installationMessage.isEmpty && !isDecrypting {
                    installStatusView
                }

                if showsConsole {
                    if isConsoleCollapsed {
                        collapsedConsoleBar
                            .transition(.opacity)
                    } else {
                        DecryptConsoleView(
                            log: decryptLog,
                            outcome: decryptOutcome,
                            appName: request.package.name,
                            bundleIdentifier: request.package.bundleIdentifier,
                            message: decryptMessage,
                            decryptedURL: decryptedURL,
                            accentColor: themeManager.accentColor,
                            onCancel: {
                                DecryptCoordinator.shared.cancel()
                            },
                            onShare: {
                                if let url = decryptedURL {
                                    onShare(url)
                                }
                            },
                            onCollapse: {
                                SoundEffects.play(.bloom)
                                withAnimation(AppMotion.gentle) {
                                    isConsoleCollapsed = true
                                }
                            },
                            morphNamespace: consoleMorphNS
                        )
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98, anchor: .top)),
                                removal: .opacity
                            )
                        )
                    }
                } else if let decryptMessage {
                    HStack(alignment: .top, spacing: 6) {
                        Text(decryptMessage)
                            .font(.app(size: 11))
                            .foregroundColor(themeManager.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 4)

                        if let url = decryptedURL {
                            Button {
                                onShare(url)
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(themeManager.accentColor)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("dc_share_decrypted".localized)
                        }
                    }
                }
            }
        }
    }

    var body: some SwiftUI.View {
        Group {
            cardContent
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog(
            "delete".localized,
            isPresented: Binding(
                get: { deleteConfirmBinding?.wrappedValue ?? false },
                set: { deleteConfirmBinding?.wrappedValue = $0 }
            ),
            titleVisibility: .visible
        ) {
            Button("delete_all".localized, role: .destructive) {
                onRequestDelete?(request)
            }
            Button("cancel".localized, role: .cancel) {}
        } message: {
            Text("delete_decrypted_hint".localized)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .fill(themeManager.subtleFill(colorScheme == .dark ? 0.05 : 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .strokeBorder(
                    themeManager.subtleFill(colorScheme == .dark ? 0.07 : 0.05),
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                .strokeBorder(themeManager.accentColor, lineWidth: isFocused ? 1.6 : 0)
                .animation(.easeInOut(duration: 0.15), value: isFocused)
                .allowsHitTesting(false)
        )
        .onAppear {
            loadExistingDecrypted()
            fileSizeText = request.localFilePath.flatMap { getFileSize(path: $0) }
            syncExpansionState()
            if !didStartGenieEmerge, UnifiedDownloadManager.shared.consumeGenieEmerge(for: request.id) {
                didStartGenieEmerge = true
                startGenieEmerge(attempts: 4)
            }
        }
        .onChange(of: request.localFilePath) {
            fileSizeText = request.localFilePath.flatMap { getFileSize(path: $0) }
        }
        .onChange(of: isRowExpanded) {
            syncExpansionState()
        }
        .onDisappear {
            isGenieEmerging = false
            expandedRequestIDs.remove(request.id)
        }
        .sheet(isPresented: $showConnectionsSheet) {
            connectionSheet
        }
        .sheet(isPresented: $showDiagnostics) {
            NavigationStack {
                DiagnosticsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("back".localized) { showDiagnostics = false }
                        }
                    }
            }
            .environment(themeManager)
        }
        .onChange(of: showConnectionsSheet) { _, presented in
            if !presented {
                UnifiedDownloadManager.shared.saveDownloadTasks()
            }
        }
        .contextMenu {
            if let url = localFileURL {
                Button {
                    onOpenDetails()
                } label: {
                    Label("detail_action".localized, systemImage: "waveform.path.ecg")
                }

                Button {
                    onShare(url)
                } label: {
                    Label("share".localized, systemImage: "square.and.arrow.up")
                }

                Button {
                    SoundEffects.play(.tap)
                    FileActivityPresenter.shared.presentSaveToFiles(fileURL: url)
                } label: {
                    Label("save".localized, systemImage: "folder.badge.plus")
                }
            }
        }
        .id(request.id)
        .islandGenieAnchor("download-\(request.id)", cornerRadius: 16)
        .opacity(isGenieEmerging ? 0 : 1)
        .allowsHitTesting(!isGenieEmerging)
    }

    private func startGenieEmerge(attempts: Int) {
        guard attempts > 0 else { return }
        let started = IslandGenie.emerge(id: "download-\(request.id)", cornerRadius: 16) {
            isGenieEmerging = false
        }
        if started {
            isGenieEmerging = true
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                startGenieEmerge(attempts: attempts - 1)
            }
        }
    }

    private func syncExpansionState() {
        if isRowExpanded {
            expandedRequestIDs.insert(request.id)
        } else {
            expandedRequestIDs.remove(request.id)
        }
    }

    private var collapsedConsoleBar: some SwiftUI.View {
        Button {
            SoundEffects.play(.bloom)
            withAnimation(AppMotion.gentle) {
                isConsoleCollapsed = false
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: decryptOutcome == .completed ? "checkmark.shield.fill" : "lock.open.fill")
                    .font(.system(size: 11, weight: .bold))
                    .symbolSwapTransition()
                    .foregroundStyle(decryptOutcome == .completed ? ThemeManager.shared.statusSuccess : themeManager.accentForeground)
                    .morph(id: "console.icon", in: consoleMorphNS)

                Text("dc_console_title".localized)
                    .font(.app(size: 11, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                    .morph(id: "console.title", in: consoleMorphNS)

                Text(collapsedConsoleStatus)
                    .font(.app(size: 10, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
                    .morph(id: "console.status", in: consoleMorphNS)

                Spacer(minLength: 4)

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
        .buttonStyle(.plain)
        .accessibilityLabel("dc_expand_log".localized)
    }

    private var collapsedConsoleStatus: String {
        switch decryptOutcome {
        case .idle: return "dc_phase_prepare".localized
        case .running: return "dc_status_running".localized
        case .completed: return "dc_status_completed".localized
        case .failed: return "dc_status_failed".localized
        case .cancelled: return "dc_status_cancelled".localized
        }
    }

    private var shouldShowProgress: Bool {
        switch request.runtime.status {
        case .waiting, .downloading, .paused, .failed, .cancelled:
            return true
        case .completed:
            return request.runtime.totalBytes > 0
        }
    }

    private var connectionEditable: Bool {
        switch request.runtime.status {
        case .waiting, .failed, .cancelled:
            return true
        default:
            return false
        }
    }

    private var connectionLimit: Int {
        DownloadConnectionSettings.clamp(request.maxConnections)
    }

    private var connectionDisplay: String {
        let active = request.runtime.activeConnections
        if status == .downloading, active > 0 {
            return "\(active)/\(connectionLimit)"
        }
        return "\(connectionLimit)"
    }

    @ViewBuilder
    private var connectionRow: some SwiftUI.View {
        if request.runtime.status != .completed {
            HStack(spacing: 6) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(themeManager.accentColor.opacity(0.9))
                Text("download_connections".localized)
                    .font(.app(size: 10.5))
                    .foregroundStyle(themeManager.textSecondary)
                Spacer(minLength: 4)
                if connectionEditable {
                    Button {
                        SoundEffects.play(.tap)
                        showConnectionsSheet = true
                    } label: {
                        Text(connectionDisplay)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(themeManager.capsuleForeground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .liquidGlassActionCapsule()
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(connectionDisplay)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(status == .downloading ? themeManager.accentForeground : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(
                                status == .downloading
                                    ? themeManager.accentColor.opacity(0.15)
                                    : themeManager.subtleFill(0.06)
                            )
                        )
                }
            }
        }
    }

    private var connectionSheet: some SwiftUI.View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.horizontal.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(themeManager.accentColor))

                    Text("download_connections".localized)
                        .font(.app(size: 16))
                        .foregroundColor(themeManager.textPrimary)

                    Spacer()

                    Text("\(connectionLimit)")
                        .font(.system(size: 22, weight: .semibold, design: .monospaced))
                        .foregroundStyle(themeManager.accentColor)
                }

                ConnectionLimitControl(
                    value: $request.maxConnections,
                    accent: themeManager.accentColor,
                    totalBytes: request.runtime.totalBytes
                )

                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("back".localized) {
                        UnifiedDownloadManager.shared.saveDownloadTasks()
                        showConnectionsSheet = false
                    }
                }
            }
        }
        .presentationDetents([.height(320)])
        .presentationDragIndicator(.visible)
    }

    private var topSection: some SwiftUI.View {
        HStack(alignment: .top, spacing: 10) {
            appIconView
            appInfoView
            Spacer(minLength: 6)
            actionButtonView
                .layoutPriority(1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            handleCardTap()
        }
    }

    private var resolvedIconURL: String? {
        let appID = request.identifier > 0 ? String(request.identifier) : nil
        let storedURL = request.package.iconURL.flatMap { URL(string: $0) }
        return TFIcon.resolvedURL(storedURL: storedURL, appID: appID)?.absoluteString
    }

    private var appIconView: some SwiftUI.View {
        Group {
            if let iconURL = resolvedIconURL, let url = URL(string: iconURL) {
                ResourceImage(
                    url: url,
                    pointSize: CGSize(width: 52, height: 52),
                    contentMode: .fill
                )
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(themeManager.subtleFill(0.08), lineWidth: 0.5)
                )
            } else {
                Image(systemName: "app.fill")
                    .font(.system(size: 20))
                    .foregroundColor(themeManager.textSecondary)
                    .frame(width: 52, height: 52)
            }
        }
    }

    private var appInfoView: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 2) {
            Text(request.package.name)
                .font(.app(size: 16, weight: .semibold))
                .foregroundColor(themeManager.textPrimary)
                .lineLimit(1)

            Text(request.package.bundleIdentifier)
                .font(.app(size: 12))
                .foregroundColor(themeManager.textSecondary)
                .lineLimit(1)

            Text(String(format: "version_x".localized, request.version))
                .font(.app(size: 12))
                .foregroundColor(themeManager.textSecondary)
                .lineLimit(1)

            if let fileSizeText {
                Text(String(format: "file_size_x".localized, fileSizeText))
                    .font(.app(size: 11))
                    .foregroundColor(themeManager.textSecondary)
                    .lineLimit(1)
            }

            HStack(spacing: 12) {
                infoTextButton(icon: "info.circle", title: "detail_action".localized) {
                    SoundEffects.play(.pop)
                    onOpenDetails()
                }

                if status == .completed {
                    infoTextButton(icon: "questionmark.circle", title: "dc_about_decrypt".localized) {
                        SoundEffects.play(.tap)
                        showDiagnostics = true
                    }
                }
            }
            .padding(.top, 1)
        }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private func infoTextButton(icon: String, title: String, action: @escaping () -> Void) -> some SwiftUI.View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.app(size: 11))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundColor(themeManager.accentColor)
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
    }

    private var actionButtonView: some SwiftUI.View {
        HStack(spacing: 6) {
            if status == DownloadStatus.completed, request.localFilePath != nil {
                decryptButton
            }
            primaryActionButton
        }
    }

    private var decryptGradient: [Color] {
        if isDecrypting {
            return [Color(red: 0.95, green: 0.31, blue: 0.28),
                    Color(red: 0.82, green: 0.18, blue: 0.20)]
        }
        return [themeManager.accentColor, themeManager.accentColor.opacity(0.85)]
    }

    private var decryptButton: some SwiftUI.View {
        Button {
            if isDecrypting {
                DecryptCoordinator.shared.cancel()
                return
            }
            startDecrypt()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isDecrypting
                      ? "xmark.circle.fill"
                      : (decryptedURL != nil ? "checkmark.circle.fill" : "lock.open.fill"))
                    .font(.system(size: 12, weight: .bold))
                    .symbolSwapTransition()

                Text(isDecrypting ? "dc_cancel".localized : "dc_action".localized)
                    .font(.app(size: 13, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundColor(.white)
            .frame(width: 88, height: 34)
            .liquidGlassActionCapsule(tint: decryptGradient[0].opacity(0.7))
        }
        .buttonStyle(.plain)
        .disabled(decryptCoordinator.isBusy
                  && decryptCoordinator.activeRequestID != request.id)
    }

    @MainActor
    private func decryptContext() -> DecryptContext {
        let account = AppStore.this.selectedAccount
        return DecryptContext(
            bundleIdentifier: request.bundleIdentifier,
            appName: request.name,
            shortVersion: request.version,
            versionId: request.versionId,
            accountKey: DecryptArtifactIndex.accountKey(
                email: account?.email ?? "",
                dsid: account?.directoryServicesIdentifier ?? ""
            ),
            accountLabel: DecryptArtifactIndex.accountLabel(email: account?.email ?? ""),
            isTestFlight: request.isTestFlight
        )
    }

    @MainActor
    private func startDecrypt() {
        guard let path = request.localFilePath else { return }
        guard FairPlayDecryptor.isAvailable else {
            let report = AppGroupDiagnostics.inspect()
            decryptMessage = report.headline + "\n" + report.facts
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                decryptOutcome = .failed
            }
            decryptLog.reset(title: "NOGROUP")
            for line in report.facts.split(separator: "\n") {
                decryptLog.append(String(line), level: .failure)
            }
            decryptLog.finish()
            return
        }
        if DecryptCoordinator.shared.isBusy {
            if DecryptCoordinator.shared.activeRequestID == request.id { return }
            decryptMessage = "dc_err_busy".localized
            return
        }

        _ = IslandGenie.swallow(id: "download-\(request.id)", cornerRadius: 16, showsIsland: true)

        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            isConsoleCollapsed = false
            isDecrypting = true
            decryptOutcome = .running
        }
        decryptMessage = nil
        decryptLog.reset(title: "INIT")
        decryptLog.append("target  \(URL(fileURLWithPath: path).lastPathComponent)", level: .info)

        let log = decryptLog
        let token = DecryptCoordinator.shared.begin(requestID: request.id)

        var backgroundTask: UIBackgroundTaskIdentifier = UIBackgroundTaskIdentifier.invalid
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "decrypt") {
            if backgroundTask != UIBackgroundTaskIdentifier.invalid {
                UIApplication.shared.endBackgroundTask(backgroundTask)
                backgroundTask = UIBackgroundTaskIdentifier.invalid
            }
        }

        let task = Task {
            if request.isTestFlight {
                let appID = request.identifier > 0 ? String(request.identifier) : ""
                if await TestFlightDownloadManager.shared.ensureSinf(ipaPath: path, appID: appID) != true {
                    await MainActor.run {
                        if backgroundTask != UIBackgroundTaskIdentifier.invalid {
                            UIApplication.shared.endBackgroundTask(backgroundTask)
                        }
                        decryptMessage = "dc_err_tf_no_sinf".localized
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            isDecrypting = false
                            decryptOutcome = .failed
                        }
                        log.append("sinf  missing", level: .failure)
                        log.finish()
                        DecryptCoordinator.shared.finish(requestID: request.id)
                    }
                    return
                }
            }
            let record = await DecryptService.decryptFull(
                ipaPath: path,
                cancelToken: token,
                context: self.decryptContext(),
                onEvent: { event in
                    log.consume(event)
                }
            )
            await MainActor.run {
                if backgroundTask != UIBackgroundTaskIdentifier.invalid {
                    UIApplication.shared.endBackgroundTask(backgroundTask)
                }
                let finalOutcome: DecryptConsoleOutcome
                if record.status == .completed {
                    finalOutcome = .completed
                } else if record.message == "dc_err_cancelled".localized {
                    finalOutcome = .cancelled
                } else {
                    finalOutcome = .failed
                }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    isDecrypting = false
                    decryptOutcome = finalOutcome
                }
                log.finish()
                DecryptCoordinator.shared.finish(requestID: request.id)

                if record.status == .completed, let output = record.outputPath {
                    decryptedURL = URL(fileURLWithPath: output)
                    decryptMessage = record.message
                    NotificationCenter.default.post(name: NSNotification.Name("DecryptedFilesChanged"), object: nil)
                    let outputURL = URL(fileURLWithPath: output)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        onShare(outputURL)
                    }
                } else {
                    decryptMessage = record.message ?? "dc_status_failed".localized
                }
            }
        }
        decryptTask = task
    }

    @MainActor
    private func loadExistingDecrypted() {
        guard decryptedURL == nil, let path = request.localFilePath else { return }
        let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let context = decryptContext()

        Task.detached(priority: .utility) {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let folder = documents.appendingPathComponent("Decrypted", isDirectory: true)
            let identity = DecryptIdentityResolver.resolve(ipaURL: URL(fileURLWithPath: path), context: context)
            var found = DecryptReuse.existingOutput(for: identity, in: folder)?.url
            if found == nil {
                for suffix in ["-decrypted.ipa", "-PARTIAL.ipa"] {
                    let candidate = folder.appendingPathComponent(stem + suffix)
                    if FileManager.default.fileExists(atPath: candidate.path) {
                        found = candidate
                        break
                    }
                }
            }
            guard let found else { return }
            await MainActor.run { decryptedURL = found }
        }
    }

    @ViewBuilder
    private var primaryActionButton: some SwiftUI.View {
        switch request.runtime.status {
        case .downloading:
            Button {
                UnifiedDownloadManager.shared.pauseDownload(request: request)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("download_pause".localized)
                        .font(.app(size: 13, weight: .semibold))
                }
                .foregroundColor(themeManager.capsuleForeground)
                .frame(width: 76, height: 32)
                .liquidGlassActionCapsule()
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("download_pause".localized)

        case .paused:
            Button {
                UnifiedDownloadManager.shared.resumeDownload(request: request)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("download_resume".localized)
                        .font(.app(size: 13, weight: .semibold))
                }
                .foregroundColor(themeManager.capsuleForeground)
                .frame(width: 76, height: 32)
                .liquidGlassActionCapsule()
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("download_resume".localized)

        case .waiting:
            EmptyView()

        case .failed, .cancelled:
            Button {
                retryDownload()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .bold))
                    Text("retry".localized)
                        .font(.app(size: 13, weight: .semibold))
                }
                .foregroundColor(ThemeManager.shared.statusWarning)
                .frame(width: 76, height: 32)
                .liquidGlassActionCapsule()
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("retry".localized)

        case .completed:
            if request.isTestFlight {
                EmptyView()
            } else if request.localFilePath != nil {
                Button {
                    guard !isInstalling else { return }
                    startInstallation(for: request)
                } label: {
                    HStack(spacing: 4) {
                        if isInstalling {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: "arrow.down.app.fill")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(isInstalling ? "installing".localized : "install".localized)
                            .font(.app(size: 13, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .frame(width: 84, height: 34)
                    .liquidGlassActionCapsule(tint: themeManager.accentColor.opacity(0.7))
                    .opacity(isInstalling ? 0.85 : 1.0)
                }
                .buttonStyle(ScaleButtonStyle())
                .disabled(isInstalling)
                .accessibilityLabel(isInstalling ? "installing".localized : "install".localized)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ThemeManager.shared.statusSuccess)
                    .accessibilityLabel("download_completed".localized)
            }
        }
    }

    private var installStatusView: some SwiftUI.View {
        HStack(alignment: .top, spacing: 6) {
            if installHandedOff {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundColor(ThemeManager.shared.statusSuccess)
            } else if isInstalling {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 12, height: 12)
            } else {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundColor(ThemeManager.shared.statusWarning)
            }

            Text(installationMessage)
                .font(.app(size: 11))
                .foregroundColor(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)
        }
        .padding(.top, 2)
    }

    private func handleCardTap() {
        if isRowExpanded { return }
        if request.runtime.status == .completed, request.localFilePath != nil {
            onOpenDetails()
        }
    }

    private func getFileSize(path: String) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attributes[.size] as? NSNumber)?.int64Value else {
            return nil
        }
        return TransferFormat.bytes(size)
    }

    private func retryDownload() {
        UnifiedDownloadManager.shared.resumeDownload(request: request)
    }

    private func startInstallation(for request: DownloadRequest) {
        guard let localFilePath = request.localFilePath, FileManager.default.fileExists(atPath: localFilePath) else {
            installationMessage = "ipa_not_found".localized
            return
        }
        guard GlobalInstallationManager.shared.startInstallation(for: request.id, title: request.name) else {
            installationMessage = "dc_err_busy".localized
            return
        }

        SoundEffects.play(.charge)
        isInstalling = true
        installHandedOff = false
        installationProgress = 0.0
        installationMessage = "preparing_install".localized

        var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
        backgroundTaskID = UIApplication.shared.beginBackgroundTask {
            DispatchQueue.main.async {
                guard backgroundTaskID != .invalid else { return }
                UIApplication.shared.endBackgroundTask(backgroundTaskID)
                backgroundTaskID = .invalid
                // The install Task keeps running; its own outcome updates the UI,
                // so only record that the system background window closed.
                installationMessage = "install_bg_expired".localized
            }
        }

        Task {
            do {
                let ipaURL = URL(fileURLWithPath: localFilePath)
                let hasSinf = TFSINF.members(ipa: ipaURL).contains {
                    $0.contains("/SC_Info/") && $0.hasSuffix(".sinf")
                }
                if !hasSinf {
                    var skipped: [String] = []
                    if TFSINF.encryptedMachOCount(ipa: ipaURL, skipped: &skipped) > 0 {
                        let appID = request.identifier > 0 ? String(request.identifier) : ""
                        guard await TestFlightDownloadManager.shared.ensureSinf(
                            ipaPath: localFilePath,
                            appID: appID
                        ) == true else {
                            throw PackageInstallationError.installationFailed("dc_err_tf_no_sinf".localized)
                        }
                    }
                }

                let ipaMetadata = readIPAInfo(at: localFilePath)
                var bundleIdentifier = ipaMetadata?.bundleIdentifier ?? request.bundleIdentifier
                var version = ipaMetadata?.version ?? request.version
                var displayName = ipaMetadata?.name ?? request.name

                if bundleIdentifier.isEmpty, request.package.identifier > 0 {
                    bundleIdentifier = await delistedBundleIdentifier(trackId: request.package.identifier)
                }
                guard !bundleIdentifier.isEmpty else {
                    throw PackageInstallationError.invalidIPAFile
                }
                if displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { displayName = bundleIdentifier }
                if version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { version = "1.0" }

                await MainActor.run {
                    installationProgress = 0.2
                    installationMessage = "verifying_package".localized
                }

                let fileAttributes = try FileManager.default.attributesOfItem(atPath: localFilePath)
                guard let fileSize = fileAttributes[.size] as? Int64, fileSize > 0,
                      localFilePath.hasSuffix(".ipa") else {
                    throw PackageInstallationError.invalidIPAFile
                }

                await MainActor.run {
                    installationProgress = 0.4
                    installationMessage = "starting_install_service".localized
                }

                let installServer = LocalInstallServer()
                do {
                    _ = try await installServer.start(
                        ipa: URL(fileURLWithPath: localFilePath),
                        bundleId: bundleIdentifier,
                        bundleVersion: version,
                        title: displayName
                    )
                } catch {
                    throw PackageInstallationError.installationFailed(error.localizedDescription)
                }

                await MainActor.run {
                    HTTPServerManager.shared.storeLocalServer(installServer, for: request.id)
                    installServer.onIPAProgress = { fraction in
                        Task { @MainActor in
                            installationProgress = 0.8 + 0.2 * max(0, min(1, fraction))
                        }
                    }
                }

                await MainActor.run {
                    installationProgress = 0.6
                    installationMessage = "preparing_install_link".localized
                }

                let installSession = URLSession(configuration: {
                    let configuration = URLSessionConfiguration.ephemeral
                    configuration.timeoutIntervalForRequest = 6
                    configuration.timeoutIntervalForResource = 15
                    configuration.connectionProxyDictionary = [:]
                    return configuration
                }())

                let healthURL = "\(installServer.installBaseURL)/health"
                var serverReady = false
                for _ in 1...20 {
                    try await Task.sleep(nanoseconds: 500_000_000)
                    guard let url = URL(string: healthURL) else { break }
                    do {
                        let (_, response) = try await installSession.data(from: url)
                        if let httpResponse = response as? HTTPURLResponse,
                           httpResponse.statusCode == 200 {
                            serverReady = true
                            break
                        }
                    } catch {
                    }
                }

                guard serverReady else {
                    SoundEffects.play(.error)
                    await MainActor.run {
                        installationMessage = "install_failed_title".localized
                        presentInstallAlert(
                            "sign_install_server_unavailable".localized,
                            title: "install_failed_title".localized
                        )
                        cleanupInstallation(request.id, failureReason: installationMessage)
                    }
                    if backgroundTaskID != .invalid {
                        UIApplication.shared.endBackgroundTask(backgroundTaskID)
                        backgroundTaskID = .invalid
                    }
                    return
                }

                await MainActor.run {
                    installationProgress = 0.8
                    installationMessage = "opening_install_page".localized
                    GlobalInstallationManager.shared.updateInstallationStep(
                        for: request.id,
                        step: "install_stage_opening_system".localized
                    )

                    let itmsURLString = installServer.itmsServicesURL

                    guard let itmsURL = URL(string: itmsURLString) else {
                        SoundEffects.play(.error)
                        installationMessage = "install_start_failed".localized
                        cleanupInstallation(request.id, failureReason: installationMessage)
                        return
                    }

                    guard UIApplication.shared.canOpenURL(itmsURL) else {
                        SoundEffects.play(.error)
                        installationMessage = "install_start_failed".localized
                        presentInstallAlert("install_open_rejected".localized)
                        cleanupInstallation(request.id, failureReason: installationMessage)
                        return
                    }

                    UIApplication.shared.open(itmsURL, options: [:]) { success in
                        DispatchQueue.main.async {
                            if success {
                                SoundEffects.play(.unlock)
                                installationMessage = "install_handed_off".localized
                                isInstalling = false
                                installHandedOff = true
                                cleanupInstallation(request.id, keepServer: true)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                                    if installHandedOff {
                                        installationMessage = ""
                                        installHandedOff = false
                                    }
                                }
                            } else {
                                SoundEffects.play(.error)
                                installationMessage = "install_start_failed".localized
                                presentInstallAlert("install_open_failed".localized)
                                cleanupInstallation(request.id, failureReason: installationMessage)
                            }
                        }
                    }
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 90) {
                    UIApplication.shared.endBackgroundTask(backgroundTaskID)
                }

            } catch {
                await MainActor.run {
                    installationMessage = error.localizedDescription
                    isInstalling = false
                    installationProgress = 0.0

                    HTTPServerManager.shared.stopServer(for: request.id)
                    GlobalInstallationManager.shared.failInstallation(
                        for: request.id,
                        reason: error.localizedDescription
                    )
                }
                UIApplication.shared.endBackgroundTask(backgroundTaskID)
            }
        }
    }

    private func cleanupInstallation(
        _ requestId: UUID,
        keepServer: Bool = false,
        failureReason: String? = nil
    ) {
        Task {
            await MainActor.run {
                isInstalling = false
                installationProgress = 0.0
                if let failureReason {
                    GlobalInstallationManager.shared.failInstallation(for: requestId, reason: failureReason)
                } else {
                    GlobalInstallationManager.shared.finishInstallation(for: requestId)
                }

                if !keepServer {
                    HTTPServerManager.shared.stopServer(for: requestId)
                } else {
                    DispatchQueue.global(qos: .background).asyncAfter(deadline: .now() + 600) {
                        Task {
                            await MainActor.run {
                                HTTPServerManager.shared.stopServer(for: requestId)
                            }
                        }
                    }
                }
            }
        }
    }
}

private func queryEncoded(_ value: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

private func delistedBundleIdentifier(trackId: Int) async -> String {
    if let url = URL(string: "https://itunes.apple.com/lookup?id=\(trackId)") {
        if let (data, _) = try? await URLSession.shared.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let results = json["results"] as? [[String: Any]],
           let bundle = results.first?["bundleId"] as? String,
           !bundle.isEmpty {
            return bundle
        }
    }

    let manager = FileManager.default
    let documents = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let searchDirectories = [
        documents.appendingPathComponent("Downloads", isDirectory: true),
        documents
    ]

    for directory in searchDirectories {
        let ipaFiles = (try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []

        for ipa in ipaFiles where ipa.pathExtension.lowercased() == "ipa" {
            guard let reader = ZipReader(url: ipa) else { continue }

            guard let metadataEntry = reader.entry(named: "iTunesMetadata.plist"),
                  let metadataData = reader.data(for: metadataEntry),
                  let metadata = try? PropertyListSerialization.propertyList(
                      from: metadataData, format: nil
                  ) as? [String: Any],
                  (metadata["trackId"] as? Int) == trackId ||
                      (metadata["adamId"] as? Int) == trackId ||
                      ((metadata["trackId"] as? String) == String(trackId))
            else { continue }

            guard let infoEntry = reader.entries.first(where: {
                $0.filename.hasPrefix("Payload/") && $0.filename.hasSuffix(".app/Info.plist")
            }),
                  let infoData = reader.data(for: infoEntry),
                  let info = try? PropertyListSerialization.propertyList(
                      from: infoData, format: nil
                  ) as? [String: Any],
                  let bundle = info["CFBundleIdentifier"] as? String,
                  !bundle.isEmpty
            else { continue }

            return bundle
        }
    }

    return ""
}

private struct IPAInstallMetadata {
    let bundleIdentifier: String
    let version: String
    let name: String
}

private func readIPAInfo(at path: String) -> IPAInstallMetadata? {
    guard let reader = ZipReader(url: URL(fileURLWithPath: path)),
          let infoEntry = reader.entries.first(where: {
              $0.filename.hasPrefix("Payload/") && $0.filename.hasSuffix(".app/Info.plist")
          }),
          let infoData = reader.data(for: infoEntry),
          let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
          let bundleIdentifier = info["CFBundleIdentifier"] as? String,
          !bundleIdentifier.isEmpty
    else { return nil }

    let version = (info["CFBundleShortVersionString"] as? String)
        ?? (info["CFBundleVersion"] as? String)
        ?? "1.0"
    let name = (info["CFBundleDisplayName"] as? String)
        ?? (info["CFBundleName"] as? String)
        ?? bundleIdentifier
    return IPAInstallMetadata(bundleIdentifier: bundleIdentifier, version: version, name: name)
}

private func resolveIPv4(_ host: String) -> String? {
    var hints = addrinfo()
    hints.ai_family = AF_INET
    hints.ai_socktype = SOCK_STREAM
    var info: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, nil, &hints, &info) == 0, let first = info else { return nil }
    defer { freeaddrinfo(first) }

    var pointer: UnsafeMutablePointer<addrinfo>? = first
    while let item = pointer {
        defer { pointer = item.pointee.ai_next }
        guard let address = item.pointee.ai_addr else { continue }
        var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(address, item.pointee.ai_addrlen, &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NUMERICHOST) == 0 {
            let value = String(cString: hostBuffer)
            if !value.isEmpty { return value }
        }
    }
    return nil
}

private func htmlEscaped(_ text: String) -> String {
    var result = text
    result = result.replacingOccurrences(of: "&", with: "&amp;")
    result = result.replacingOccurrences(of: "<", with: "&lt;")
    result = result.replacingOccurrences(of: ">", with: "&gt;")
    result = result.replacingOccurrences(of: "\"", with: "&quot;")
    result = result.replacingOccurrences(of: "'", with: "&#39;")
    return result
}

private func jsEscaped(_ text: String) -> String {
    text
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "'", with: "\\'")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
        .replacingOccurrences(of: "</", with: "<\\/")
        .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
        .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
}

/// Single-quoted JS string literal for text assigned to `textContent`.
private func jsText(_ text: String) -> String {
    "'" + jsEscaped(text) + "'"
}

/// Single-quoted JS string literal for markup assigned to `innerHTML`.
/// `text` is HTML-escaped before JS-escaping, so a translated apostrophe or quote
/// can never terminate the literal and break the whole install script.
private func jsHTML(_ prefix: String, _ text: String, _ suffix: String = "") -> String {
    jsText(prefix + htmlEscaped(text) + suffix)
}

func currentLocalIPv4() -> String? {
    var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPointer) == 0, let first = ifaddrPointer else { return nil }
    defer { freeifaddrs(ifaddrPointer) }

    var preferred: String?
    var fallback: String?
    var pointer = first
    while true {
        let interface = pointer.pointee
        if interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
            let name = String(cString: interface.ifa_name)
            let lowerName = name.lowercased()
            let isVirtual = lowerName.hasPrefix("utun") || lowerName.hasPrefix("tap") ||
                lowerName.hasPrefix("tun") || lowerName.hasPrefix("ipsec") ||
                lowerName.hasPrefix("wg") || lowerName.hasPrefix("ppp") ||
                lowerName.hasPrefix("awdl") || lowerName.hasPrefix("llw")
            var address = interface.ifa_addr.pointee
            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(
                &address,
                socklen_t(interface.ifa_addr.pointee.sa_len),
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            ) == 0 {
                let ip = String(cString: hostBuffer)
                if !isVirtual && !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") {
                    if name == "en0" {
                        preferred = ip
                    } else if fallback == nil {
                        fallback = ip
                    }
                }
            }
        }
        guard let next = interface.ifa_next else { break }
        pointer = next
    }
    return preferred ?? fallback
}

#if canImport(UIKit)
func presentInstallAlert(_ message: String, title: String = "install_failed_title".localized) {
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
          let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
          let root = window.rootViewController else { return }

    var top = root
    while let presented = top.presentedViewController {
        top = presented
    }

    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "ok".localized, style: .default))
    top.present(alert, animated: true)
}
#endif
