import SwiftUI

struct DeviceIdentityView: View {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    private enum Status {
        case info(String)
        case success(String)
        case warning(String)

        var text: String {
            switch self {
            case .info(let text), .success(let text), .warning(let text): return text
            }
        }

        var isWarning: Bool {
            if case .warning = self { return true }
            return false
        }
    }

    @State private var serialInput = ""
    @State private var status: Status?
    @State private var resolvedSerial: String?
    @State private var udid: String?

    private var trimmedInput: String {
        serialInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasManualOverride: Bool {
        StoreIdentityOverride.serialNumber != nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("device_serial_field_title".localized)
                            .font(.app(size: 13, weight: .semibold))
                            .foregroundStyle(themeManager.textPrimary)
                        TextField("device_serial_field_placeholder".localized, text: $serialInput)
                            .font(.system(size: 13, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(themeManager.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))
                        Text("device_serial_field_hint".localized)
                            .font(.app(size: 11))
                            .foregroundStyle(themeManager.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        Button {
                            autoDetect()
                        } label: {
                            Label("device_serial_auto_detect".localized, systemImage: "arrow.clockwise")
                                .font(.app(size: 13, weight: .medium))
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            save()
                        } label: {
                            Text("save".localized)
                                .font(.app(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(trimmedInput.isEmpty)
                    }

                    if hasManualOverride {
                        Button(role: .destructive) {
                            clearManualOverride()
                        } label: {
                            Label("device_serial_clear_manual".localized, systemImage: "xmark.circle")
                                .font(.app(size: 13, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                    }

                    if let status {
                        Text(status.text)
                            .font(.app(size: 11))
                            .foregroundStyle(status.isWarning ? themeManager.statusWarning : themeManager.statusSuccess)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        infoRow("device_serial_current".localized, resolvedSerial ?? "device_serial_not_set".localized)
                        infoRow("UDID", udid ?? "device_serial_udid_unavailable".localized)
                        infoRow("device_serial_model".localized, StoreIdentityOverride.deviceModel)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(themeManager.surfacePrimary, in: RoundedRectangle(cornerRadius: 12))

                    Text("device_serial_privacy_note".localized)
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background {
                LiquidGlassBackdrop()
                    .environment(themeManager)
                    .ignoresSafeArea()
            }
            .navigationTitle("device_serial_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("done".localized) { dismiss() }
                        .font(.app(size: 16, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                }
            }
        }
        .onAppear(perform: reload)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.app(size: 11))
                .foregroundStyle(themeManager.textSecondary)
                .fixedSize()
                .frame(minWidth: 44, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(themeManager.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func reload() {
        serialInput = StoreIdentityOverride.serialNumber ?? DeviceSerial.resolve() ?? ""
        resolvedSerial = DeviceSerial.resolve()
        udid = StoreIdentityOverride.deviceUDID
    }

    private func autoDetect() {
        if let value = DeviceSerial.autoDetect() {
            serialInput = value
            status = .success("device_serial_auto_detected_status".localized)
        } else {
            status = .warning("device_serial_auto_detect_failed".localized)
        }
    }

    private func save() {
        StoreIdentityOverride.serialNumber = trimmedInput
        resolvedSerial = DeviceSerial.resolve()
        Haptics.success()
        status = .success("device_serial_saved_status".localized)
    }

    private func clearManualOverride() {
        StoreIdentityOverride.serialNumber = nil
        _ = DeviceSerial.refresh()
        reload()
        Haptics.light()
        status = .info("device_serial_cleared_status".localized)
    }
}
