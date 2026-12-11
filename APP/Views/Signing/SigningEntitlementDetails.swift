import Foundation
import CoreFoundation

enum SigningEntitlementFormatter {
    static func text(for value: Any) -> String {
        if let string = value as? String { return string }
        if isBoolean(value) {
            return (value as? Bool) == true ? "true" : "false"
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        if let date = value as? Date {
            return dateTextFormatter.string(from: date)
        }
        if let data = value as? Data {
            return "<\(data.count) bytes>\n\(hexPreview(data))"
        }
        if let array = value as? [Any] {
            if array.allSatisfy({ $0 is String || $0 is NSNumber }) {
                return array.map { "• \(text(for: $0))" }.joined(separator: "\n")
            }
            return prettyJSON(array) ?? array.map { text(for: $0) }.joined(separator: "\n")
        }
        if let dictionary = value as? [String: Any] {
            return prettyJSON(dictionary)
                ?? dictionary.keys.sorted().map { "\($0): \(text(for: dictionary[$0]!))" }.joined(separator: "\n")
        }
        return String(describing: value)
    }

    static func isBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static let dateTextFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return formatter
    }()

    private static func prettyJSON(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    private static func hexPreview(_ data: Data) -> String {
        let prefix = data.prefix(64)
        let hex = prefix.map { String(format: "%02X", $0) }.joined(separator: " ")
        return data.count > prefix.count ? hex + " …" : hex
    }
}

enum SigningEntitlementExtendedCatalog {
    private struct Entry {
        let category: SigningEntitlementCategory
        let critical: Bool
        let en: String
        let zhHans: String
        let zhHant: String
    }

    static func info(for key: String) -> SigningEntitlementInfo? {
        if let entry = entries[key] {
            return SigningEntitlementInfo(
                title: humanize(key),
                description: localized(entry),
                category: entry.category,
                isCritical: entry.critical
            )
        }
        return nil
    }

    static func category(for key: String) -> SigningEntitlementCategory? {
        entries[key]?.category ?? inferredCategory(key)
    }

    private static func localized(_ entry: Entry) -> String {
        let language = LanguageManager.shared.currentLanguage
        switch language {
        case .zhHans:
            return entry.zhHans
        case .zhHant:
            return entry.zhHant
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
            if preferred.contains("hant") || preferred.contains("-tw") || preferred.contains("-hk") || preferred.contains("-mo") {
                return entry.zhHant
            }
            if preferred.contains("zh") {
                return entry.zhHans
            }
            return entry.en
        default:
            return entry.en
        }
    }

    private static func humanize(_ key: String) -> String {
        let stripped = key
            .replacingOccurrences(of: "com.apple.developer.", with: "")
            .replacingOccurrences(of: "com.apple.security.", with: "")
            .replacingOccurrences(of: "com.apple.", with: "")
        let parts = stripped.split(whereSeparator: { $0 == "." || $0 == "-" || $0 == "_" })
        return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static func inferredCategory(_ key: String) -> SigningEntitlementCategory {
        let lower = key.lowercased()
        if lower.contains("application-groups") { return .appGroup }
        if lower.contains("keychain") { return .keychain }
        if lower.contains("aps-") || lower.contains("usernotifications") || lower.contains("push") {
            return .push
        }
        if lower.contains("icloud") || lower.contains("ubiquity") || lower.contains("cloudkit") {
            return .icloud
        }
        if lower.contains("network") || lower.contains("vpn") || lower.contains("wifi") || lower.contains("devicecheck") {
            return .network
        }
        if lower.contains("associated-domains") || lower.contains("web-browser") || lower.contains("autofill") {
            return .web
        }
        if lower.contains("healthkit") || lower.contains("homekit") || lower.contains("game-center")
            || lower.contains("in-app-payments") || lower.contains("pass-type") || lower.contains("nfc")
            || lower.contains("media") || lower.contains("camera") || lower.contains("sensitivecontent") {
            return .media
        }
        if lower.contains("siri") || lower.contains("intents") { return .siri }
        return .other
    }

    private static let entries: [String: Entry] = [
        "com.apple.developer.team-identifier": Entry(
            category: .core, critical: true,
            en: "Team identifier that owns this app. It must match the signing certificate and provisioning profile.",
            zhHans: "标识该 App 所属的开发团队，签名时必须与证书和描述文件一致。",
            zhHant: "標識此 App 所屬的開發團隊，簽名時必須與憑證和描述檔一致。"
        ),
        "com.apple.application-identifier": Entry(
            category: .core, critical: true,
            en: "Full application identifier prefixed with the team identifier.",
            zhHans: "带团队前缀的完整 App 标识符。",
            zhHant: "帶團隊前綴的完整 App 識別碼。"
        ),
        "com.apple.developer.aps-environment": Entry(
            category: .push, critical: false,
            en: "APNs environment for push notifications: development or production.",
            zhHans: "推送通知环境：development 为开发环境，production 为生产环境。",
            zhHant: "推播通知環境：development 為開發環境，production 為生產環境。"
        ),
        "com.apple.developer.usernotifications.time-sensitive": Entry(
            category: .push, critical: false,
            en: "Allows sending time-sensitive notifications that can break through Focus modes.",
            zhHans: "允许发送时效性通知，可穿透专注模式。",
            zhHant: "允許傳送時效性通知，可穿透專注模式。"
        ),
        "com.apple.developer.icloud-services": Entry(
            category: .icloud, critical: false,
            en: "Declares the iCloud services used by the app, such as CloudKit, CloudDocuments, or KeyValueStore.",
            zhHans: "声明 App 使用的 iCloud 服务，例如 CloudKit、CloudDocuments、KeyValueStore。",
            zhHant: "宣告 App 使用的 iCloud 服務，例如 CloudKit、CloudDocuments、KeyValueStore。"
        ),
        "com.apple.developer.icloud-container-environment": Entry(
            category: .icloud, critical: false,
            en: "Selects the iCloud container environment: Development or Production.",
            zhHans: "选择 iCloud 容器环境：Development 或 Production。",
            zhHant: "選擇 iCloud 容器環境：Development 或 Production。"
        ),
        "com.apple.developer.icloud-container-development-container-identifiers": Entry(
            category: .icloud, critical: false,
            en: "iCloud container identifiers available in the development environment.",
            zhHans: "开发环境下可用的 iCloud 容器标识符列表。",
            zhHant: "開發環境下可用的 iCloud 容器識別碼列表。"
        ),
        "com.apple.developer.ubiquity-container-identifiers": Entry(
            category: .icloud, critical: false,
            en: "iCloud document containers used with the ubiquity (iCloud Drive) APIs.",
            zhHans: "与 iCloud Drive（ubiquity）文档接口配合使用的容器列表。",
            zhHant: "與 iCloud Drive（ubiquity）文件介面配合使用的容器列表。"
        ),
        "com.apple.developer.networking.wifi-info": Entry(
            category: .network, critical: false,
            en: "Allows reading current Wi-Fi network details such as SSID and BSSID.",
            zhHans: "允许读取当前 Wi-Fi 网络信息，例如 SSID 和 BSSID。",
            zhHant: "允許讀取目前 Wi-Fi 網路資訊，例如 SSID 和 BSSID。"
        ),
        "com.apple.developer.networking.multicast": Entry(
            category: .network, critical: false,
            en: "Allows sending and receiving IP multicast traffic.",
            zhHans: "允许收发 IP 组播流量。",
            zhHant: "允許收發 IP 群播流量。"
        ),
        "com.apple.developer.applesignin": Entry(
            category: .web, critical: false,
            en: "Enables Sign in with Apple for the app and its associated domains.",
            zhHans: "允许 App 使用「通过 Apple 登录」，并与关联域名配合。",
            zhHant: "允許 App 使用「透過 Apple 登入」，並與關聯網域配合。"
        ),
        "com.apple.developer.nfc.readersession.formats": Entry(
            category: .media, critical: false,
            en: "Declares the NFC tag formats the app is allowed to read.",
            zhHans: "声明 App 可读取的 NFC 标签格式。",
            zhHant: "宣告 App 可讀取的 NFC 標籤格式。"
        ),
        "com.apple.developer.healthkit.access": Entry(
            category: .media, critical: false,
            en: "Additional HealthKit data access categories granted to the app.",
            zhHans: "授予 App 的额外 HealthKit 数据访问类别。",
            zhHant: "授予 App 的額外 HealthKit 資料存取類別。"
        ),
        "com.apple.developer.family-controls": Entry(
            category: .media, critical: false,
            en: "Allows using Family Controls and Screen Time APIs.",
            zhHans: "允许使用家人控制与屏幕使用时间接口。",
            zhHant: "允許使用家人控制與螢幕使用時間介面。"
        ),
        "com.apple.developer.default-data-protection": Entry(
            category: .core, critical: false,
            en: "Sets the default data protection class for files created by the app.",
            zhHans: "设置 App 创建文件的默认数据保护等级，例如 NSFileProtectionComplete。",
            zhHant: "設定 App 建立檔案的預設資料保護等級，例如 NSFileProtectionComplete。"
        ),
        "com.apple.developer.kernel.increased-memory-limit": Entry(
            category: .core, critical: false,
            en: "Allows the app to exceed the default memory limit on supported devices.",
            zhHans: "允许 App 在支持的设备上突破默认内存上限。",
            zhHant: "允許 App 在支援的裝置上突破預設記憶體上限。"
        ),
        "com.apple.developer.kernel.extended-virtual-addressing": Entry(
            category: .core, critical: false,
            en: "Allows the app to use extended virtual addressing.",
            zhHans: "允许 App 使用扩展虚拟寻址。",
            zhHant: "允許 App 使用擴展虛擬定址。"
        ),
        "com.apple.developer.ClassKit-environment": Entry(
            category: .other, critical: false,
            en: "Selects the ClassKit environment: development or production.",
            zhHans: "选择 ClassKit 环境：development 或 production。",
            zhHant: "選擇 ClassKit 環境：development 或 production。"
        ),
        "com.apple.developer.weatherkit": Entry(
            category: .other, critical: false,
            en: "Enables WeatherKit weather data access.",
            zhHans: "允许访问 WeatherKit 天气数据。",
            zhHant: "允許存取 WeatherKit 天氣資料。"
        ),
        "com.apple.developer.maps": Entry(
            category: .other, critical: false,
            en: "Enables Apple Maps integration entitlements.",
            zhHans: "启用 Apple 地图集成相关权限。",
            zhHant: "啟用 Apple 地圖整合相關權限。"
        ),
        "com.apple.developer.carplay-audio": Entry(
            category: .other, critical: false,
            en: "Allows the app to provide a CarPlay audio experience.",
            zhHans: "允许 App 提供 CarPlay 音频体验。",
            zhHant: "允許 App 提供 CarPlay 音訊體驗。"
        ),
        "com.apple.developer.carplay-communication": Entry(
            category: .other, critical: false,
            en: "Allows the app to provide CarPlay calling or messaging features.",
            zhHans: "允许 App 提供 CarPlay 通话或消息功能。",
            zhHant: "允許 App 提供 CarPlay 通話或訊息功能。"
        ),
        "com.apple.developer.push-to-talk": Entry(
            category: .push, critical: false,
            en: "Enables the Push to Talk framework for voice communication.",
            zhHans: "启用 Push to Talk 对讲框架。",
            zhHant: "啟用 Push to Talk 對講框架。"
        ),
        "com.apple.developer.sensitivecontentanalysis": Entry(
            category: .media, critical: false,
            en: "Allows using the Sensitive Content Analysis framework.",
            zhHans: "允许使用敏感内容分析框架。",
            zhHant: "允許使用敏感內容分析框架。"
        ),
        "com.apple.developer.background-tasks": Entry(
            category: .other, critical: false,
            en: "Declares background task identifiers the app may schedule.",
            zhHans: "声明 App 可调度的后台任务标识符。",
            zhHant: "宣告 App 可排程的背景任務識別碼。"
        ),
        "com.apple.developer.web-browser": Entry(
            category: .web, critical: false,
            en: "Allows hosting a third-party browser engine on iOS.",
            zhHans: "允许在 iOS 上使用第三方浏览器内核。",
            zhHant: "允許在 iOS 上使用第三方瀏覽器核心。"
        ),
        "com.apple.developer.authentication-services.autofill-credential-provider": Entry(
            category: .web, critical: false,
            en: "Allows the app to provide credential autofill for other apps and websites.",
            zhHans: "允许 App 为其他 App 和网站提供凭据自动填充。",
            zhHant: "允許 App 為其他 App 和網站提供憑證自動填入。"
        ),
        "com.apple.developer.avfoundation.multitasking-camera-access": Entry(
            category: .media, critical: false,
            en: "Allows camera access while the app is running in a multitasking window.",
            zhHans: "允许 App 在多任务窗口中继续使用相机。",
            zhHant: "允許 App 在多工視窗中繼續使用相機。"
        ),
        "com.apple.developer.media-device-identifiers": Entry(
            category: .media, critical: false,
            en: "Provides identifiers for connected media devices.",
            zhHans: "提供已连接媒体设备的标识符。",
            zhHant: "提供已連接媒體裝置的識別碼。"
        ),
        "com.apple.developer.coremedia.hls.low-latency": Entry(
            category: .media, critical: false,
            en: "Allows low-latency HLS playback with Core Media.",
            zhHans: "允许使用 Core Media 进行低延迟 HLS 播放。",
            zhHant: "允許使用 Core Media 進行低延遲 HLS 播放。"
        )
    ]
}
