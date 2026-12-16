import SwiftUI
import UIKit

struct DecryptedFileItem: Identifiable {
    let url: URL
    let size: Int64
    let modified: Date
    let artifact: DecryptArtifact?

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var isPartial: Bool { name.contains("-PARTIAL") }

    var displayName: String {
        name
            .replacingOccurrences(of: "-PARTIAL.ipa", with: "")
            .replacingOccurrences(of: "-decrypted.ipa", with: "")
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var dateText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: modified)
    }

    var evidenceText: String? {
        guard let artifact else { return nil }
        var parts: [String] = []
        if !artifact.versionLabel.isEmpty { parts.append(artifact.versionLabel) }
        if let account = artifact.accountLabel, !account.isEmpty { parts.append(account) }
        if artifact.reusedCount > 0 { parts.append("dc_reused".localized(artifact.reusedCount)) }
        if !artifact.licenseDigest.isEmpty {
            parts.append("lic " + String(artifact.licenseDigest.prefix(8)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct DecryptedFilesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themeManager

    @State private var items: [DecryptedFileItem] = []
    @State private var shareItem: ShareFile?
    @State private var pendingDelete: DecryptedFileItem?

    static var folderURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Decrypted", isDirectory: true)
    }

    var body: some View {
        NavigationStack {
            List {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 34))
                            .foregroundStyle(.tertiary)
                        Text("decrypted_files_empty".localized)
                            .font(.app(.subheadline))
                            .foregroundStyle(themeManager.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(items) { item in
                            row(item)
                                .listRowBackground(Color.clear)
                        }
                        .onDelete(perform: delete)
                    } header: {
                        Text(summary)
                            .foregroundStyle(themeManager.textSecondary)
                    }
                }
            }
            .listRowBackground(Color.clear)
            .glassListBackground()
            .navigationTitle("decrypted_files_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("back".localized) { dismiss() }
                        .font(.app(size: 15, weight: .semibold))
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityView(items: [item.url])
            }
            .confirmationDialog(
                "delete".localized,
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("delete".localized, role: .destructive) {
                    SoundEffects.play(.swipe)
                    if let target = pendingDelete {
                        IslandGenie.swallow(id: "decrypted-\(target.id)", cornerRadius: 10)
                        try? FileManager.default.removeItem(at: target.url)
                        reload()
                        NotificationCenter.default.post(name: NSNotification.Name("DecryptedFilesChanged"), object: nil)
                    }
                    pendingDelete = nil
                }
                Button("cancel".localized, role: .cancel) {
                    pendingDelete = nil
                }
            } message: {
                Text(pendingDelete?.name ?? "")
            }
            .onAppear { reload() }
        }
    }

    private var summary: String {
        let total = items.reduce(Int64(0)) { $0 + $1.size }
        let size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
        return "decrypted_files_total".localized(items.count, size)
    }

    private func row(_ item: DecryptedFileItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.isPartial ? "exclamationmark.triangle.fill" : "shippingbox.fill")
                .font(.system(size: 15))
                .foregroundStyle(item.isPartial ? .orange : themeManager.accentForeground)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                    .font(.app(.subheadline))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(item.sizeText)
                    Text("·")
                    Text(item.dateText)
                    if item.isPartial {
                        Text("·")
                        Text("decrypted_files_partial".localized)
                            .foregroundStyle(.orange)
                    }
                }
                .font(.app(.caption))
                .foregroundStyle(themeManager.textSecondary)
                if let evidence = item.evidenceText {
                    Text(evidence)
                        .font(.app(.caption2))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            Button {
                SoundEffects.play(.swoosh)
                shareItem = ShareFile(url: item.url)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(themeManager.accentForeground)
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                SoundEffects.play(.warning)
                pendingDelete = item
            } label: {
                Label("delete".localized, systemImage: "trash")
            }
        }
        .islandGenieAnchor("decrypted-\(item.id)", cornerRadius: 10)
    }

    private func delete(at offsets: IndexSet) {
        SoundEffects.play(.swipe)
        if offsets.count == 1, let index = offsets.first, items.indices.contains(index) {
            IslandGenie.swallow(id: "decrypted-\(items[index].id)", cornerRadius: 10)
        }
        let manager = FileManager.default
        for index in offsets {
            try? manager.removeItem(at: items[index].url)
        }
        reload()
    }

    private func reload() {
        let manager = FileManager.default
        try? manager.createDirectory(at: Self.folderURL, withIntermediateDirectories: true)

        let urls = (try? manager.contentsOfDirectory(
            at: Self.folderURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        )) ?? []

        let artifacts = DecryptArtifactIndex.load(in: Self.folderURL)
        let artifactMap = Dictionary(artifacts.map { ($0.outputName, $0) }) { first, _ in first }

        items = urls
            .filter { $0.pathExtension.lowercased() == "ipa" }
            .map { url in
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                return DecryptedFileItem(
                    url: url,
                    size: Int64(values?.fileSize ?? 0),
                    modified: values?.contentModificationDate ?? .distantPast,
                    artifact: artifactMap[url.lastPathComponent]
                )
            }
            .sorted { $0.modified > $1.modified }
    }
}

struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {
        guard let popover = controller.popoverPresentationController else { return }
        popover.sourceView = controller.view
        popover.sourceRect = CGRect(
            x: controller.view.bounds.midX,
            y: controller.view.bounds.midY,
            width: 0,
            height: 0
        )
        popover.permittedArrowDirections = []
    }
}
