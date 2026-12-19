import SwiftUI

struct DeviceIdentityView: View {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    @State private var serialInput = ""
    @State private var detected: String?
    @State private var status: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("设备序列号 · 脱壳用")
                            .font(.app(size: 13, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                        TextField("例如 FYKX9VWKWL", text: $serialInput)
                            .font(.system(size: 13, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .padding(10)
                            .background(themeManager.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))
                        Text("iOS 26+ 的包默认发 UUID 通用授权，系统不认。下载时带上序列号，苹果才会换发个性化 sinf；不填就会一直卡在 UUID。")
                            .font(.app(size: 11))
                            .foregroundStyle(themeManager.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        Button {
                            autoDetect()
                        } label: {
                            Label("自动获取", systemImage: "arrow.clockwise")
                                .font(.app(size: 13, weight: .medium))
                        }
                        .buttonStyle(.bordered)

                        Button {
                            save()
                        } label: {
                            Text("保存")
                                .font(.app(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(serialInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let status {
                        Text(status)
                            .font(.app(size: 11))
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        infoRow("当前", DeviceSerial.resolve() ?? "未设置")
                        infoRow("UDID", StoreIdentityOverride.deviceUDID ?? "未读取到")
                        infoRow("型号", StoreIdentityOverride.deviceModel)
                    }
                    .padding(12)
                    .background(themeManager.surfacePrimary, in: RoundedRectangle(cornerRadius: 10))

                    Text("序列号只用于商店请求的 serialNumber / X-Apple-I-SRL-NO，不改包、不改签名。填一次即可，之后所有下载都会带上。")
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
            .background {
                LiquidGlassBackdrop()
                    .ignoresSafeArea()
            }
            .navigationTitle("设备序列号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("back".localized) { dismiss() }
                        .font(.app(size: 16, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                }
            }
        }
        .onAppear {
            serialInput = StoreIdentityOverride.serialNumber ?? DeviceSerial.resolve() ?? ""
            detected = DeviceSerial.autoDetect()
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.app(size: 11))
                .foregroundStyle(themeManager.textSecondary)
                .frame(width: 40, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(themeManager.textPrimary)
                .textSelection(.enabled)
        }
    }

    private func autoDetect() {
        if let value = DeviceSerial.autoDetect() {
            serialInput = value
            detected = value
            status = "已自动读取，点保存生效。"
        } else {
            status = "系统没给序列号，请从 设置 › 通用 › 关于本机 手动抄一次。"
        }
    }

    private func save() {
        let value = serialInput.trimmingCharacters(in: .whitespacesAndNewlines)
        StoreIdentityOverride.serialNumber = value
        _ = DeviceSerial.refresh()
        status = "已保存。之后重新下载一次，才会换成个性化授权。"
    }
}
