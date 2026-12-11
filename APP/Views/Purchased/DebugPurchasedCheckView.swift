#if DEBUG
import SwiftUI

struct DebugPurchasedCheckView: View {
    static func sample(_ index: Int) -> OwnedApp {
        let icon = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("icon_test.png")
        return OwnedApp(
            id: "\(1000 + index)",
            bundleID: "bundle.\(index)",
            name: "Item \(index)",
            version: index % 4 == 3 ? "" : "ver\(index)",
            purchaseDate: Date(),
            iconURL: FileManager.default.fileExists(atPath: icon.path) ? icon : nil
        )
    }

    var body: some View {
        PurchasedListView(items: (0..<2000).map(Self.sample), onRefresh: {}, onDownload: { _ in })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .onAppear { FrameHitchMonitor.shared.start(label: "new") }
    }
}

struct DebugLegacyPurchasedCheckView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ObservedObject private var downloadManager = UnifiedDownloadManager.shared

    private let apps: [OwnedApp] = (0..<2000).map(DebugPurchasedCheckView.sample)

    var body: some View {
        HostedCollectionList(items: apps, refresh: nil) { app in
            row(app)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .onAppear { FrameHitchMonitor.shared.start(label: "legacy") }
    }

    private func row(_ app: OwnedApp) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: app.iconURL) { image in
                image.resizable().aspectRatio(contentMode: .fit)
            } placeholder: {
                Color.gray.opacity(0.2)
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.app(.body)).lineLimit(1)
                Text(app.bundleID).font(.app(.caption)).foregroundColor(themeManager.textSecondary).lineLimit(1)
                if !app.version.isEmpty {
                    Text("v\(app.version)").font(.app(.caption2)).foregroundColor(themeManager.textSecondary)
                }
            }

            Spacer(minLength: 8)

            if isDownloading(app) {
                ProgressView()
                    .frame(width: 64)
            } else {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Text("download".localized)
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.accentColor))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("download".localized)
            }
        }
        .contentShape(Rectangle())
        .frame(height: 72)
    }

    private func isDownloading(_ app: OwnedApp) -> Bool {
        downloadManager.downloadRequests.contains { request in
            request.bundleIdentifier == app.bundleID &&
            (request.runtime.status == .waiting || request.runtime.status == .downloading || request.runtime.status == .paused)
        }
    }
}
#endif
