import MarkdownUI
import SwiftUI
import UIKit

struct UpdateSheet: View {
    var checker: UpdateChecker
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var downloader = UpdateDownloader()
    @State private var shareItem: ShareFile?
    @State private var cachedBaseIPA: URL?

    private var accent: Color { themeManager.accentColor }
    private var onAccent: Color { themeManager.onAccent }

    private var latest: AppRelease? { checker.latestRelease }
    private var asset: AppReleaseAsset? { checker.ipaAsset }

    private var displayedReleases: [AppRelease] {
        if !checker.changelog.isEmpty { return checker.changelog }
        return latest.map { [$0] } ?? []
    }

    private var localBaseIPA: URL? {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Updates", isDirectory: true)
            .appendingPathComponent("APP_\(checker.currentVersion).ipa")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 14) {
                        headerCard
                        changelogCard
                    }
                    .padding(16)
                }
                actionBar
            }
            .background {
                LiquidGlassBackdrop()
                    .environment(themeManager)
            }
            .navigationTitle("update_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("close".localized) { dismiss() }
                        .font(.app(size: 14, weight: .semibold))
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { cachedBaseIPA = localBaseIPA }
        .onDisappear { downloader.cancel() }
        .onChange(of: downloader.phase) { _, phase in
            guard case .finished(let url) = phase else { return }
            shareItem = ShareFile(url: url)
        }
        .sheet(item: $shareItem) { file in
            ActivityView(items: [file.url])
        }
    }

    private var headerCard: some View {
        GlassSurface(cornerRadius: AppCorner.r(20), blur: 18, saturation: 1.7, tintOpacity: 0.08) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accent, accent.opacity(0.55)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 44, height: 44)
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(onAccent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("v\(latest?.version ?? "-")")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("update_current_version".localized(checker.currentVersion))
                        .font(.app(size: 11))
                        .foregroundStyle(themeManager.textSecondary)
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 5) {
                    Text(EnvironmentDetector.shared.environmentDescription)
                        .font(.app(size: 10, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(accent.opacity(0.15)))
                    if let asset {
                        Text(DownloadByteFormatter.file.string(fromByteCount: asset.size))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(themeManager.textSecondary)
                    }
                }
            }
            .padding(14)
        }
    }

    private var changelogCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("update_changelog".localized)
                .font(.app(size: 12, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)

            ForEach(displayedReleases) { release in
                VStack(alignment: .leading, spacing: 8) {
                    Text("v\(release.version)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))

                    if let text = changelogBody(release.body) {
                        Markdown(text)
                            .markdownTheme(.changelog(accent: accent))
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("update_no_notes".localized)
                            .font(.app(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                }

                if release.id != displayedReleases.last?.id {
                    Divider().overlay(themeManager.borderSecondary).opacity(0.4)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(20), style: .continuous)
                .fill(themeManager.subtleFill(0.05))
        )
    }

    private var isPreparing: Bool {
        if case .preparing = downloader.phase { return true }
        return false
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            if downloader.isDownloading {
                HStack {
                    Spacer()
                    if isPreparing {
                        ProgressView()
                            .frame(height: 72)
                    } else {
                        UpdateProgressRing(progress: downloader.progressFraction, tint: accent)
                    }
                    Spacer()
                }
                .padding(.bottom, 2)
            }

            Button(action: primaryAction) {
                HStack(spacing: 8) {
                    Image(systemName: primaryIcon)
                        .font(.system(size: 14, weight: .bold))
                    Text(primaryTitle)
                        .font(.app(size: 15, weight: .semibold))
                }
                .foregroundStyle(onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                        .fill(accent)
                )
                .opacity(isPreparing ? 0.55 : 1)
                .contentShape(RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isPreparing)

            if case .failed(let message) = downloader.phase {
                Text("update_install_failed".localized(message))
                    .font(.app(size: 11))
                    .foregroundStyle(themeManager.statusDanger)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(hintText)
                    .font(.app(size: 10.5))
                    .foregroundStyle(themeManager.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .monospacedDigit()
            }

            Button {
                checker.openReleasesPage()
            } label: {
                Text("update_view_github".localized)
                    .font(.app(size: 12, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .themedGlassCard(cornerRadius: 16)
    }

    private var primaryTitle: String {
        switch downloader.phase {
        case .preparing:
            return "update_preparing".localized
        case .downloading:
            return "update_cancel".localized
        case .finished:
            return "update_share".localized
        default:
            return cachedBaseIPA != nil
                ? "update_incremental".localized
                : "update_download".localized
        }
    }

    private var primaryIcon: String {
        switch downloader.phase {
        case .preparing:
            return "hourglass"
        case .downloading:
            return "xmark"
        case .finished:
            return "square.and.arrow.up"
        default:
            return "square.and.arrow.down"
        }
    }

    private var hintText: String {
        switch downloader.phase {
        case .finished(let url):
            return "update_downloaded".localized(url.lastPathComponent)
        case .preparing:
            return "update_preparing_hint".localized
        case .downloading where downloader.isIncremental && downloader.totalBytes > 0:
            return "update_incremental_progress".localized(
                DownloadByteFormatter.file.string(fromByteCount: downloader.downloadedBytes),
                DownloadByteFormatter.file.string(fromByteCount: downloader.totalBytes)
            )
        case .downloading(let fraction):
            guard let asset, asset.size > 0 else { break }
            let downloaded = Int64(Double(asset.size) * min(max(fraction, 0), 1))
            return "update_download_progress".localized(
                DownloadByteFormatter.file.string(fromByteCount: downloaded),
                DownloadByteFormatter.file.string(fromByteCount: asset.size)
            )
        default:
            break
        }
        return cachedBaseIPA != nil
            ? "update_incremental_hint".localized
            : "update_share_hint".localized
    }

    private func primaryAction() {
        switch downloader.phase {
        case .preparing:
            break
        case .downloading:
            downloader.cancel()
        case .finished(let url):
            shareItem = ShareFile(url: url)
        case .idle, .failed:
            Task { await startDownload() }
        }
    }

    @MainActor
    private func startDownload() async {
        if checker.ipaAsset == nil {
            await checker.refreshAssetsIfNeeded()
        }
        guard let asset = checker.ipaAsset else {
            downloader.fail("update_asset_unavailable".localized)
            return
        }
        let version = latest?.version ?? "latest"
        if let base = cachedBaseIPA {
            downloader.startIncremental(
                newURL: asset.browserDownloadURL,
                newSize: asset.size,
                version: version,
                baseURL: base
            )
        } else {
            downloader.start(url: asset.browserDownloadURL, version: version)
        }
    }

    private func changelogBody(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
