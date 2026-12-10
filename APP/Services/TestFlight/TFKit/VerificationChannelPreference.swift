import AppleAuth
import Foundation

/// 登录时验证码走哪个渠道，由用户在登录前选定。两条登录线共用：
/// TestFlight（TFLogin.signIn -> Device.login）和 App Store
///（AuthenticationManager 的 GSA 先行路径）都读这一个偏好。
///
/// 语义（对应原生 `aauth_verification_method`）：
/// - `.automatic`：不指定，沿用 Apple 默认（有受信任设备先推设备，没有则短信）。
///   这是旧行为，默认保持不变。
/// - `.trustedDevice`：`AAUTH_VERIFY_TRUSTED_DEVICE`，码发到受信任设备。
/// - `.sms`：`AAUTH_VERIFY_SMS`，码以短信发到受信任手机号；有多个号码时
///   由 `TFLogin.PhoneRelay` 弹选择器，单号码自动选中。
///
/// 注意：渠道只在登录调用开始前生效。Apple 最终仍可能按账号状态拒绝
/// 某个渠道（例如账号没绑受信任手机号却强制选短信），此时登录失败，
/// 应改回“自动”重试；输码中途换渠道不在本次实现里。
public enum VerificationChannelPreference: String, CaseIterable, Sendable {
    case automatic
    case trustedDevice
    case sms

    public static let defaultsKey = "verification_channel_preference"

    public static var stored: VerificationChannelPreference {
        get {
            guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
                  let value = VerificationChannelPreference(rawValue: raw) else {
                return .automatic
            }
            return value
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    /// 映射到 AppleAuth 的原生验证方式。automatic 对应 0，与旧代码
    /// `Verification()` 不传 method 的默认值一致。
    public var verificationMethod: VerificationMethod {
        switch self {
        case .automatic: return .automatic
        case .trustedDevice: return .trustedDevice
        case .sms: return .sms
        }
    }

    /// 是否需要走 GSA 先行路径（App Store 线用）。automatic 沿用旧的
    /// Store plist 登录，不做任何额外动作。
    public var needsExplicitChannel: Bool { self != .automatic }

    public var titleKey: String {
        switch self {
        case .automatic: return "verification_channel_automatic"
        case .trustedDevice: return "verification_channel_trusted_device"
        case .sms: return "verification_channel_sms"
        }
    }
}
