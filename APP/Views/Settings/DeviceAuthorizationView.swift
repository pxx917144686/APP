import SwiftUI

struct DeviceAuthorizationView: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var serialField = ""
    @State private var guidField = ""
    @State private var statusText: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                card
                footer
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("设备授权")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "person.text.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                Text("个性化授权")
                    .font(.app(size: 15, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                Spacer()
                if let serial = DeviceSerial.resolve() {
                    Text(serial)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(ThemeManager.shared.statusSuccess)
                } else {
                    Text("未设置")
                        .font(.app(size: 11, weight: .semibold))
                        .foregroundStyle(ThemeManager.shared.statusWarning)
                }
            }

            Text("iOS 26+ 的新格式 App 需要带真实序列号下载，苹果才会下发个性化授权；老 App 不受影响。序列号在 设置 → 通用 → 关于本机 → 序列号。")
                .font(.app(size: 11))
                .foregroundStyle(themeManager.textSecondary)

            TextField("设备序列号（留空 = 自动探测）", text: $serialField)
                .font(.system(size: 12, design: .monospaced))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(8)
                .background(themeManager.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))

            TextField("GUID / Wi-Fi 地址（可选，12 位 hex）", text: $guidField)
                .font(.system(size: 12, design: .monospaced))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(8)
                .background(themeManager.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 10) {
                Button {
                    StoreIdentityOverride.serialNumber = serialField
                    StoreIdentityOverride.guid = guidField
                    reload()
                    statusText = "已保存，下一次下载生效"
                } label: {
                    Text("保存").font(.app(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)

                Button {
                    if let detected = DeviceSerial.refresh() {
                        serialField = detected
                        statusText = "自动获取成功"
                    } else {
                        statusText = "自动获取失败，请手动填写"
                    }
                } label: {
                    Text("自动获取").font(.app(size: 13, weight: .medium))
                }
                .buttonStyle(.bordered)

                Button {
                    StoreIdentityOverride.serialNumber = nil
                    StoreIdentityOverride.guid = nil
                    serialField = ""
                    guidField = ""
                    statusText = "已清除"
                } label: {
                    Text("清除").font(.app(size: 13, weight: .medium))
                }
                .buttonStyle(.bordered)
            }

            if let statusText {
                Text(statusText)
                    .font(.app(size: 11))
                    .foregroundStyle(themeManager.textSecondary)
            }
        }
        .padding(12)
        .background(themeManager.surfacePrimary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var footer: some View {
        Text("下载时会自动带上 serialNumber、X-Apple-I-SRL-NO、X-Apple-Device-UDID、X-Apple-Device-Model；若拿到的仍是通用授权，App 会自动重下一次。")
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
    }

    private func reload() {
        serialField = StoreIdentityOverride.serialNumber ?? ""
        guidField = StoreIdentityOverride.guid ?? ""
    }
}
