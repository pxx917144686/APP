import SwiftUI

/// 登录前选验证码渠道：自动 / 受信任设备 / 短信。TestFlight 登录页和
/// App Store 添加账号页共用。选择即写入
/// `VerificationChannelPreference.stored`，下次登录默认沿用。
/// 渠道只在登录开始前生效，登录进行中改选不影响本次登录。
struct VerificationChannelPicker: View {
    @Binding var channel: VerificationChannelPreference
    /// 登录进行中时禁用，避免用户误以为改选能影响本次登录。
    var disabled: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("verification_channel".localized)
                .font(.app(.headline))
            Picker("verification_channel".localized, selection: $channel) {
                ForEach(VerificationChannelPreference.allCases, id: \.self) { option in
                    Text(option.titleKey.localized).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .disabled(disabled)
            // 持久化不在这里做：绑定的两端（TestFlightDownloadManager /
            // AppStore 的 verificationChannel）都在 didSet 里写
            // UserDefaults，避免重复写和 Binding 的 onChange 类型问题。
            Text("verification_channel_hint".localized)
                .font(.app(.caption))
                .foregroundColor(.secondary)
        }
    }
}

/// 多个受信任手机号时用的选择列表。调用方传入号码和选号回调，
/// 选后由调用方把 id 交给 `TFLogin.PhoneRelay.select(_:)`。
struct VerificationPhonePickerSheet: View {
    let phones: [TFLogin.TrustedPhone]
    let onSelect: (Int64) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(phones) { phone in
                        Button {
                            onSelect(phone.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "message.fill")
                                Text(phone.displayNumber)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                            }
                        }
                    }
                } header: {
                    Text("verification_phone_choose".localized)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("verification_channel_sms".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("cancel".localized) { onCancel() }
                }
            }
        }
    }
}
