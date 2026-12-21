import SwiftUI
import UIKit

struct SigningIPACard: SwiftUI.View {
    @Environment(ThemeManager.self) private var themeManager
    let selectedIPA: SigningIPAInfo?
    let isLoading: Bool
    let accent: Color
    let colorScheme: ColorScheme
    let onPick: () -> Void
    let onImportFiles: () -> Void
    let onClear: () -> Void
    let onAnalyze: () -> Void

    @StateObject private var analysis = IPADetailsModel()

    var body: some SwiftUI.View {
        SigningSectionCard(
            title: "sign_ipa_section".localized,
            icon: "shippingbox.fill",
            accent: accent
        ) {
            if isLoading {
                loadingRow
            } else if let selectedIPA {
                content(selectedIPA)
            } else {
                SigningEmptyRow(
                    icon: "shippingbox",
                    title: "sign_no_ipa".localized,
                    actionTitle: "sign_choose_ipa".localized,
                    accent: accent,
                    action: onPick
                )
            }
        }
        .task(id: selectedIPA?.url) {
            guard let url = selectedIPA?.url else {
                analysis.cancel()
                return
            }
            analysis.loadBrief(url: url)
        }
        .onDisappear { analysis.cancel() }
    }

    private var loadingRow: some SwiftUI.View {
        HStack(spacing: 10) {
            DoubleHelixIndicator(color: accent, amplitude: 6)
            Text("sign_loading_ipa".localized)
                .font(.app(size: 11))
                .foregroundStyle(themeManager.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }

    private func content(_ ipa: SigningIPAInfo) -> some SwiftUI.View {
        VStack(spacing: 11) {
            HStack(alignment: .top, spacing: 11) {
                iconView
                VStack(alignment: .leading, spacing: 4) {
                    Text(ipa.displayName)
                        .font(.app(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                    Text(ipa.bundleIdentifier)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 5) {
                        SigningMetaText(title: "sign_version".localized, value: ipa.version)
                        SigningMetaText(title: "sign_ipa_size".localized, value: ipa.sizeText)
                        if ipa.isEncrypted {
                            Label("sign_ipa_encrypted_tag".localized, systemImage: "lock.fill")
                                .font(.app(size: 8, weight: .bold))
                                .foregroundStyle(ThemeManager.shared.statusDanger)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(ThemeManager.shared.statusDanger.opacity(0.10)))
                        }
                    }
                }
                Spacer(minLength: 0)
                menuButton
            }

            if let details = analysis.details {
                metricsGrid(details)
                if details.isScanning {
                    ProgressView(value: Double(details.scannedFiles), total: Double(max(1, details.scanTotal)))
                        .tint(accent)
                        .scaleEffect(y: 0.7)
                }
            }

            actionRow
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(themeManager.subtleFill(colorScheme == .dark ? 0.05 : 0.03))
        )
    }

    private var iconView: some SwiftUI.View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.22), accent.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if let icon = analysis.icon {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(themeManager.accentForeground)
            }
        }
        .frame(width: 46, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(themeManager.subtleFill(0.08), lineWidth: 0.5)
        )
    }

    private var menuButton: some SwiftUI.View {
        Button {
            ActionMenuPresenter.shared.present(
                ActionMenuRequest(items: [
                    ActionMenuItem(
                        title: "sign_from_downloads".localized,
                        icon: "arrow.down.circle",
                        action: onPick
                    ),
                    ActionMenuItem(
                        title: "sign_from_files".localized,
                        icon: "doc.badge.plus",
                        action: onImportFiles
                    ),
                    ActionMenuItem(
                        title: "sign_clear".localized,
                        icon: "xmark.circle",
                        role: .destructive,
                        action: onClear
                    )
                ])
            )
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(themeManager.textSecondary)
        }
        .buttonStyle(.plain)
    }

    private func metricsGrid(_ details: IPADetails) -> some SwiftUI.View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 3)
        let extensions = details.components.filter { $0.kind == .appex }.count
        let encrypted = details.isEncrypted
        return LazyVGrid(columns: columns, spacing: 7) {
            SigningMetricTile(
                title: "detail_arch".localized,
                value: details.architectures.isEmpty ? "—" : details.architectures.joined(separator: "/")
            )
            SigningMetricTile(
                title: "detail_min_os".localized,
                value: details.minimumOS.isEmpty ? "—" : "iOS \(details.minimumOS)"
            )
            SigningMetricTile(
                title: "sign_preflight_extensions".localized,
                value: "\(extensions)"
            )
            SigningMetricTile(
                title: "detail_encrypted".localized,
                value: encrypted ? "YES" : "NO",
                tint: encrypted ? ThemeManager.shared.statusDanger : ThemeManager.shared.statusSuccess
            )
            SigningMetricTile(
                title: "sign_entitlements_title".localized,
                value: "\(details.entitlements.count)"
            )
            SigningMetricTile(
                title: "detail_section_components".localized,
                value: "\(details.components.count)"
            )
        }
    }

    private var actionRow: some SwiftUI.View {
        HStack(spacing: 8) {
            Button(action: onAnalyze) {
                HStack(spacing: 5) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 9, weight: .bold))
                    Text("detail_action".localized)
                        .font(.app(size: 10, weight: .semibold))
                }
                .foregroundStyle(themeManager.accentForeground)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Capsule().fill(accent.opacity(0.10)))
            }
            .buttonStyle(.plain)

            Button(action: onPick) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 9, weight: .bold))
                    Text("sign_choose_ipa".localized)
                        .font(.app(size: 10, weight: .semibold))
                }
                .foregroundStyle(themeManager.textSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Capsule().fill(themeManager.subtleFill(0.05)))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)
        }
    }
}
