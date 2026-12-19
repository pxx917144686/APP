import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @Environment(ThemeManager.self) private var themeManager

    @State private var crashText: String?
    @State private var showClearCrashConfirm = false
    @State private var showDeviceIdentity = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                infoCard
                serialCard
                pageCard("流程", icon: "arrow.triangle.branch") {
                    Text("新格式仍是少数，但 iOS 26+ 的新构建默认发 UUID 通用授权。特殊的是授权，不是加密。")
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("多数 App · 老包")
                            .font(.app(size: 11, weight: .semibold))
                            .foregroundStyle(ThemeManager.shared.statusSuccess)
                        Text("sinf · 1032 B · user/priv 绑定账号 · Loon、Surge 这类")
                            .font(.app(size: 10))
                            .foregroundStyle(themeManager.textSecondary)
                        chipRow(["下载", "SC_Info: sinf", "脱壳 · mremap", "完成"], color: ThemeManager.shared.statusSuccess, highlights: [2])
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Google · iOS 26+ 新构建")
                            .font(.app(size: 11, weight: .semibold))
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                        Text("UUID · 754 B · PKCS#7 通用授权 · 没有 user/priv · 如 Google 450.3")
                            .font(.app(size: 10))
                            .foregroundStyle(themeManager.textSecondary)
                        chipRow(["下载", "SC_Info: UUID", "系统拒绝", "带序列号重下", "SC_Info: sinf", "脱壳 · mremap", "完成"], color: ThemeManager.shared.statusWarning, highlights: [1, 2, 3, 5])
                        Text("多出来的就这一步：UUID 授权系统不认，要用设备身份重下一次换 sinf。")
                            .font(.app(size: 10))
                            .foregroundStyle(themeManager.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(themeManager.accentForeground)
                            Text("展开「脱壳 · mremap」")
                                .font(.app(size: 11, weight: .semibold))
                                .foregroundStyle(themeManager.accentForeground)
                        }
                        Text("mremap 就是脱壳那一刻：调 mremap_encrypted 让 fairplayd 把加密页解成明文。下面这条管线，就是这一步内部在干什么。")
                            .font(.app(size: 10))
                            .foregroundStyle(themeManager.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(themeManager.accentForeground.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))

                    pipeline
                }
                pageCard("源码", icon: "chevron.left.forwardslash.chevron.right") {
                    CodeSampleView()
                }
                if let text = crashText, !text.isEmpty {
                    crashCard(text)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 110)
        }
        .background {
            LiquidGlassBackdrop()
                .ignoresSafeArea()
        }
        .navigationTitle("关于脱壳")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .sheet(isPresented: $showDeviceIdentity) {
            DeviceIdentityView()
                .environment(themeManager)
        }
        .alert("清空崩溃日志？", isPresented: $showClearCrashConfirm) {
            Button("清空", role: .destructive) {
                CrashLogger.clear()
                reload()
            }
            Button("取消", role: .cancel) { }
        }
    }

    private var infoCard: some View {
        pageCard("运行信息", icon: "iphone") {
            VStack(alignment: .leading, spacing: 6) {
                infoRow("App", appVersion)
                infoRow("系统", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                infoRow("设备", StoreIdentityOverride.deviceModel)
                infoRow("序列号", DeviceSerial.resolve() ?? "未设置")
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.app(size: 12))
                .foregroundStyle(themeManager.textSecondary)
                .frame(width: 56, alignment: .leading)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(themeManager.textPrimary)
                .textSelection(.enabled)
        }
    }

    private var serialCard: some View {
        Button {
            showDeviceIdentity = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "simcard.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                    .frame(width: 28, height: 28)
                    .background(themeManager.accentForeground.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("设备序列号")
                        .font(.app(size: 15, weight: .semibold))
                        .foregroundStyle(themeManager.textPrimary)
                    Text("iOS 26+ 的 UUID 通用授权，靠它换个性化授权")
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                }

                Spacer(minLength: 0)

                Text(DeviceSerial.resolve() ?? "未设置")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DeviceSerial.resolve() == nil ? ThemeManager.shared.statusDanger : themeManager.textSecondary)
                    .lineLimit(1)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeManager.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(themeManager.surfacePrimary, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func flowLane(title: String, subtitle: String, color: Color, steps: [String], note: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.app(size: 12, weight: .semibold))
                .foregroundStyle(color)
            Text(subtitle)
                .font(.app(size: 10))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        Text(step)
                            .font(.app(size: 10, weight: .medium))
                            .foregroundStyle(themeManager.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(color.opacity(0.12), in: Capsule())
                        if index < steps.count - 1 {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(themeManager.textSecondary.opacity(0.6))
                        }
                    }
                }
            }
            if let note {
                Text(note)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    private var pipeline: some View {
        VStack(alignment: .leading, spacing: 2) {
            pipeRow(domain: "APP", color: .blue, title: "下载带身份",
                    detail: "serialNumber / X-Apple-I-SRL-NO / X-Apple-Device-UDID / X-Apple-Device-Model")
            pipeArrow(.purple)
            pipeRow(domain: "APP", color: .indigo, title: "判定授权",
                    detail: "SC_Info 头 8 字节：'sinf' 直接脱；'UUID' 先重下换授权")
            pipeArrow(.blue)
            pipeRow(domain: "APP", color: .blue, title: "前置",
                    detail: "App Group 可写 · 空间 ≥ 源包 × 4 · dynamic-codesigning 可用")
            pipeArrow(.teal)
            pipeRow(domain: "解压", color: .teal, title: "解包",
                    detail: "fp_zip_unpack → fpwork-<UUID> / Payload/<App>.app")
            pipeArrow(ThemeManager.shared.statusWarning)
            pipeRow(domain: "硬盘", color: ThemeManager.shared.statusWarning, title: "复制授权",
                    detail: "Manifest.plist 的 SinfReplicationPaths → 每个 Mach-O 的 SC_Info/<name>.sinf")
            pipeArrow(.purple)
            pipeRow(domain: "内存", color: .purple, title: "解析",
                    detail: "LC_ENCRYPTION_INFO_64 取 cryptoff / cryptsize / cryptid")
            pipeArrow(.purple)
            pipeRow(domain: "内存", color: .purple, title: "映射",
                    detail: "mmap(fd, PROT_READ, MAP_PRIVATE)；slice_off 与 cryptoff 按页对齐")
            pipeArrow(.purple)
            pipeRow(domain: "内存", color: .purple, title: "解密调用",
                    detail: "mremap_encrypted(addr, cryptsize, cid=2, cputype, cpusubtype)")
            pipeArrow(ThemeManager.shared.statusDanger)
            pipeRow(domain: "内核", color: ThemeManager.shared.statusDanger, title: "内核",
                    detail: "text_crypter_create → FairPlayIOKit → fairplayd")
            pipeArrow(ThemeManager.shared.statusWarning)
            pipeRow(domain: "硬盘", color: ThemeManager.shared.statusWarning, title: "找授权",
                    detail: "fairplayd 打开同目录 SC_Info/<name>.sinf")
            pipeArrow(.purple)
            pipeRow(domain: "内存", color: .purple, title: "读回",
                    detail: "vm_read_overwrite 逐页读；analyze_pair 算 changed / 熵 / ret 数")
            pipeArrow(ThemeManager.shared.statusWarning)
            pipeRow(domain: "硬盘", color: ThemeManager.shared.statusWarning, title: "写回",
                    detail: "pwrite 明文到 slice_off + cryptoff，再把 cryptid 清 0")
            pipeArrow(.teal)
            pipeRow(domain: "解压", color: .teal, title: "打包",
                    detail: "fp_zip_pack → Documents/Decrypted/<name>-decrypted.ipa")
            pipeArrow(.blue)
            pipeRow(domain: "APP", color: .blue, title: "重签",
                    detail: "cryptid=0 后原签名失效，安装前重签")
        }
    }

    private func pipeRow(domain: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(domain)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                .frame(width: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(size: 11, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                Text(detail)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func pipeArrow(_ color: Color) -> some View {
        Image(systemName: "arrow.down")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.leading, 14)
    }

    private func chipRow(_ steps: [String], color: Color, highlights: Set<Int>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    Text(step)
                        .font(.app(size: 10, weight: highlights.contains(index) ? .semibold : .regular))
                        .foregroundStyle(highlights.contains(index) ? color : themeManager.textPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(
                            (highlights.contains(index) ? color.opacity(0.22) : color.opacity(0.09)),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .stroke(color.opacity(highlights.contains(index) ? 0.65 : 0.2), lineWidth: 1)
                        )
                    if index < steps.count - 1 {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(themeManager.textSecondary.opacity(0.6))
                    }
                }
            }
        }
    }

    private func pageCard<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
                Text(title)
                    .font(.app(size: 15, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.surfacePrimary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func crashCard(_ text: String) -> some View {
        pageCard("上次崩溃记录", icon: "ladybug.fill") {
            HStack(spacing: 10) {
                ShareLink(item: CrashLogger.fileURL) {
                    Text("分享")
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                }
                Button {
                    showClearCrashConfirm = true
                } label: {
                    Text("清空")
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                }
                .buttonStyle(.plain)
            }
            ScrollView {
                Text(text)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 280)
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private func reload() {
        crashText = CrashLogger.lastCrash
    }
}
