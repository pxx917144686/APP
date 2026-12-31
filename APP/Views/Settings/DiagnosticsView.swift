import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @Environment(ThemeManager.self) private var themeManager

    @State private var crashText: String?
    @State private var showClearCrashConfirm = false
    @State private var showDeviceIdentity = false
    @State private var resolvedSerial: String?

    private struct PipeStep {
        let domain: String
        let color: Color
        let title: String
        let detail: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                infoCard
                serialCard
                flowCard
                pageCard("diag_source_title".localized, icon: "chevron.left.forwardslash.chevron.right") {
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
                .environment(themeManager)
                .ignoresSafeArea()
        }
        .navigationTitle("diag_title".localized)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .sheet(isPresented: $showDeviceIdentity, onDismiss: {
            resolvedSerial = DeviceSerial.resolve()
        }) {
            DeviceIdentityView()
                .environment(themeManager)
        }
        .alert("diag_clear_crash_confirm".localized, isPresented: $showClearCrashConfirm) {
            Button("clear".localized, role: .destructive) {
                CrashLogger.clear()
                reload()
            }
            Button("cancel".localized, role: .cancel) { }
        }
    }

    private var infoCard: some View {
        pageCard("diag_info_title".localized, icon: "iphone") {
            VStack(alignment: .leading, spacing: 6) {
                infoRow("App", appVersion)
                infoRow("diag_info_system".localized, "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                infoRow("diag_info_device".localized, StoreIdentityOverride.deviceModel)
                infoRow("diag_info_serial".localized, resolvedSerial ?? "device_serial_not_set".localized)
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.app(size: 12))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize()
                .frame(minWidth: 56, alignment: .leading)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(themeManager.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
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
                    Text("device_serial_title".localized)
                        .font(.app(size: 15, weight: .semibold))
                        .foregroundStyle(themeManager.textPrimary)
                        .lineLimit(1)
                    Text("device_serial_row_subtitle".localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)

                Text(resolvedSerial ?? "device_serial_not_set".localized)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(resolvedSerial == nil ? themeManager.statusDanger : themeManager.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeManager.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(themeManager.surfacePrimary, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(SettingsRowPressStyle(cornerRadius: 12, sound: .tick))
    }

    private var flowCard: some View {
        pageCard("diag_flow_title".localized, icon: "arrow.triangle.branch") {
            Text("diag_flow_intro".localized)
                .font(.app(size: 11))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("diag_flow_legacy_title".localized)
                    .font(.app(size: 11, weight: .semibold))
                    .foregroundStyle(themeManager.statusSuccess)
                Text("diag_flow_legacy_desc".localized)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                chipRow(
                    ["download".localized, "SC_Info: sinf", "diag_step_decrypt".localized, "done".localized],
                    color: themeManager.statusSuccess,
                    highlights: [2]
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("diag_flow_google_title".localized)
                    .font(.app(size: 11, weight: .semibold))
                    .foregroundStyle(themeManager.statusWarning)
                Text("diag_flow_google_desc".localized)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                chipRow(
                    [
                        "download".localized,
                        "SC_Info: UUID",
                        "diag_step_rejected".localized,
                        "diag_step_redownload".localized,
                        "SC_Info: sinf",
                        "diag_step_decrypt".localized,
                        "done".localized
                    ],
                    color: themeManager.statusWarning,
                    highlights: [1, 2, 3, 5]
                )
                Text("diag_flow_google_note".localized)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(themeManager.accentForeground)
                    Text("diag_mremap_title".localized)
                        .font(.app(size: 11, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                }
                Text("diag_mremap_desc".localized)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(themeManager.accentForeground.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            pipeline
        }
    }

    private var pipeline: some View {
        let warning = themeManager.statusWarning
        let danger = themeManager.statusDanger
        let steps: [PipeStep] = [
            PipeStep(domain: "APP", color: .blue, title: "diag_pipe_download_title".localized,
                     detail: "serialNumber / X-Apple-I-SRL-NO / X-Apple-Device-UDID / X-Apple-Device-Model"),
            PipeStep(domain: "APP", color: .indigo, title: "diag_pipe_auth_title".localized,
                     detail: "diag_pipe_auth_detail".localized),
            PipeStep(domain: "APP", color: .blue, title: "diag_pipe_precheck_title".localized,
                     detail: "diag_pipe_precheck_detail".localized),
            PipeStep(domain: "diag_domain_archive".localized, color: .teal, title: "diag_pipe_unpack_title".localized,
                     detail: "fp_zip_unpack → fpwork-<UUID> / Payload/<App>.app"),
            PipeStep(domain: "diag_domain_disk".localized, color: warning, title: "diag_pipe_sinf_title".localized,
                     detail: "diag_pipe_sinf_detail".localized),
            PipeStep(domain: "diag_domain_memory".localized, color: .purple, title: "diag_pipe_parse_title".localized,
                     detail: "diag_pipe_parse_detail".localized),
            PipeStep(domain: "diag_domain_memory".localized, color: .purple, title: "diag_pipe_map_title".localized,
                     detail: "diag_pipe_map_detail".localized),
            PipeStep(domain: "diag_domain_memory".localized, color: .purple, title: "diag_pipe_decrypt_title".localized,
                     detail: "mremap_encrypted(addr, cryptsize, cid=2, cputype, cpusubtype)"),
            PipeStep(domain: "diag_domain_kernel".localized, color: danger, title: "diag_pipe_kernel_title".localized,
                     detail: "text_crypter_create → FairPlayIOKit → fairplayd"),
            PipeStep(domain: "diag_domain_disk".localized, color: warning, title: "diag_pipe_locate_title".localized,
                     detail: "diag_pipe_locate_detail".localized),
            PipeStep(domain: "diag_domain_memory".localized, color: .purple, title: "diag_pipe_readback_title".localized,
                     detail: "diag_pipe_readback_detail".localized),
            PipeStep(domain: "diag_domain_disk".localized, color: warning, title: "diag_pipe_writeback_title".localized,
                     detail: "diag_pipe_writeback_detail".localized),
            PipeStep(domain: "diag_domain_archive".localized, color: .teal, title: "diag_pipe_pack_title".localized,
                     detail: "fp_zip_pack → Documents/Decrypted/<name>-decrypted.ipa"),
            PipeStep(domain: "APP", color: .blue, title: "diag_pipe_resign_title".localized,
                     detail: "diag_pipe_resign_detail".localized)
        ]

        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                pipeRow(step)
                if index < steps.count - 1 {
                    pipeArrow(steps[index + 1].color)
                }
            }
        }
    }

    private func pipeRow(_ step: PipeStep) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(step.domain)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(step.color)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(step.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                .frame(minWidth: 34, alignment: .leading)
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                    .font(.app(size: 11, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                Text(step.detail)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(step.color.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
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
                    let highlighted = highlights.contains(index)
                    Text(step)
                        .font(.app(size: 10, weight: highlighted ? .semibold : .regular))
                        .foregroundStyle(highlighted ? color : themeManager.textPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(color.opacity(highlighted ? 0.22 : 0.09), in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(color.opacity(highlighted ? 0.65 : 0.2), lineWidth: 1)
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
        pageCard("diag_crash_title".localized, icon: "ladybug.fill") {
            HStack(spacing: 10) {
                ShareLink(item: CrashLogger.fileURL) {
                    Text("share".localized)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                }
                Button {
                    showClearCrashConfirm = true
                } label: {
                    Text("clear".localized)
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
        resolvedSerial = DeviceSerial.resolve()
    }
}
