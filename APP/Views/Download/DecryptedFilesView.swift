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

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    var dateText: String {
        Self.dateFormatter.string(from: modified)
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

enum DecryptedSortKey: String, CaseIterable {
    case time, name, size

    var title: String {
        switch self {
        case .time: return "dc_sort_time".localized
        case .name: return "dc_sort_name".localized
        case .size: return "dc_sort_size".localized
        }
    }
}

struct DecryptedFilesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var items: [DecryptedFileItem] = []
    @State private var shareItem: ShareFile?
    @State private var pendingDelete: DecryptedFileItem?
    @State private var renameTarget: DecryptedFileItem?
    @State private var renameText = ""
    @State private var renameShake = 0
    @State private var renameError: String?
    @State private var sortKey: DecryptedSortKey = .time

    static let changeNotification = Notification.Name("DecryptedFilesChanged")

    static var folderURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Decrypted", isDirectory: true)
    }

    private var displayItems: [DecryptedFileItem] {
        switch sortKey {
        case .time: return items
        case .name: return items.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        case .size: return items.sorted { $0.size > $1.size }
        }
    }

    private var totalSizeText: String {
        ByteCountFormatter.string(
            fromByteCount: displayItems.reduce(Int64(0)) { $0 + $1.size },
            countStyle: .file
        )
    }

    var body: some View {
        NavigationStack {
            list
        }
    }

    private var list: some View {
        List {
            if items.isEmpty {
                emptyState
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            } else {
                Section {
                    ForEach(displayItems) { item in
                        row(item)
                            .listRowBackground(Color.clear)
                    }
                    .onDelete(perform: delete)
                } header: {
                    headerSummary
                }
            }
        }
        .listRowBackground(Color.clear)
        .glassListBackground()
        .glassPresentationBackground()
        .navigationTitle("decrypted_files_title".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                trailingControls
            }
        }
        .sheet(item: $shareItem) { item in
            ActivityView(items: [item.url])
        }
        .alert(
            "delete".localized,
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { target in
            Button("delete".localized, role: .destructive) {
                SoundEffects.play(.swipe)
                IslandGenie.swallow(id: "decrypted-\(target.id)", cornerRadius: 12)
                try? FileManager.default.removeItem(at: target.url)
                DecryptArtifactIndex.remove(outputName: target.name, in: Self.folderURL)
                reload()
                NotificationCenter.default.post(name: Self.changeNotification, object: nil)
                pendingDelete = nil
            }
            Button("cancel".localized, role: .cancel) {
                pendingDelete = nil
            }
        } message: { target in
            Text(target.name)
        }
        .sheet(item: $renameTarget) { target in
            renameSheet(target)
        }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: Self.changeNotification)) { _ in
            reload()
        }
    }

    private var headerSummary: some View {
        HStack(spacing: 6) {
            GlassCounter(
                value: Double(displayItems.count),
                locale: .current,
                maximumFractionDigits: 0,
                fontSize: 14,
                weight: .semibold,
                color: themeManager.textPrimary
            )
            Text(" · \(totalSizeText)")
            Spacer(minLength: 0)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(themeManager.textSecondary)
    }

    private var trailingControls: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("dc_sort_title".localized, selection: $sortKey) {
                    ForEach(DecryptedSortKey.allCases, id: \.rawValue) { key in
                        Text(key.title).tag(key)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .background {
                GlassSurface(cornerRadius: 20, showsHighlight: true) {
                    Color.clear
                }
            }
            .clipShape(Capsule())

            Button("back".localized) { dismiss() }
                .font(.app(size: 15, weight: .semibold))
        }
    }

    private var emptyState: some View {
        ZStack {
            LiquidLensGrid(cols: 13, rows: 5, cell: 40, lineColor: .primary.opacity(0.08))
                .liquidLens(cornerRadius: 20, rim: 26, strength: 12)
                .opacity(0.7)

            VStack(spacing: 12) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 34))
                    .foregroundStyle(.tertiary)
                Text("decrypted_files_empty".localized)
                    .font(.app(.subheadline))
                    .foregroundStyle(themeManager.textSecondary)
                GlassButton(
                    title: "dc_go_decrypt".localized,
                    size: .sm,
                    paneTint: themeManager.accentColor,
                    icon: "wand.and.stars",
                    iconPosition: .start
                ) {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenDecryptTool"), object: nil)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private func row(_ item: DecryptedFileItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.isPartial ? "exclamationmark.triangle.fill" : "shippingbox.fill")
                .font(.system(size: 15))
                .foregroundStyle(item.isPartial ? themeManager.statusWarning : themeManager.accentColor)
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
                            .foregroundStyle(themeManager.statusWarning)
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

            Menu {
                Button { beginRename(item) } label: {
                    Label("dc_rename".localized, systemImage: "pencil")
                }
                Button {
                    SoundEffects.play(.swoosh)
                    shareItem = ShareFile(url: item.url)
                } label: {
                    Label("share".localized, systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    SoundEffects.play(.warning)
                    pendingDelete = item
                } label: {
                    Label("delete".localized, systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .background {
                GlassSurface(cornerRadius: 20, showsHighlight: true) {
                    Color.clear
                }
            }
            .clipShape(Capsule())
        }
        .islandGenieAnchor("decrypted-\(item.id)", cornerRadius: 12)
    }

    private func renameSheet(_ target: DecryptedFileItem) -> some View {
        VStack(spacing: 14) {
            Text("dc_rename".localized)
                .font(.app(size: 16, weight: .semibold))
                .foregroundStyle(themeManager.textPrimary)

            GlassInput(
                label: "dc_rename_new".localized,
                placeholder: target.name,
                icon: "pencil",
                clearable: true,
                size: .lg,
                text: $renameText,
                shakeTrigger: renameShake,
                errorMessage: renameError
            )

            GlassButton(
                title: "dc_rename_confirm".localized,
                size: .lg,
                paneTint: themeManager.accentColor,
                action: { commitRename(target) }
            )
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(themeManager.backgroundSecondary)
        .presentationDetents([.height(240)])
    }

    private func commitRename(_ target: DecryptedFileItem) {
        let newName = renameText.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty else {
            renameError = "dc_rename_empty".localized
            renameShake += 1
            return
        }
        let finalName = newName.hasSuffix(".ipa") ? newName : newName + ".ipa"
        guard finalName != target.name else {
            renameTarget = nil
            return
        }
        let newURL = target.url.deletingLastPathComponent().appendingPathComponent(finalName)
        do {
            try FileManager.default.moveItem(at: target.url, to: newURL)
            DecryptArtifactIndex.rename(outputName: target.name, to: finalName, in: Self.folderURL)
            SoundEffects.play(.rise)
            Haptics.soft()
            renameTarget = nil
            renameText = ""
            renameError = nil
            reload()
            NotificationCenter.default.post(name: Self.changeNotification, object: nil)
        } catch {
            renameError = "dc_rename_exists".localized
            renameShake += 1
        }
    }

    private func beginRename(_ item: DecryptedFileItem) {
        renameText = item.displayName
        renameError = nil
        renameTarget = item
    }

    private func delete(at offsets: IndexSet) {
        SoundEffects.play(.swipe)
        let targets = offsets.compactMap { index -> DecryptedFileItem? in
            displayItems.indices.contains(index) ? displayItems[index] : nil
        }
        guard !targets.isEmpty else { return }
        for target in targets {
            IslandGenie.swallow(id: "decrypted-\(target.id)", cornerRadius: 12)
            try? FileManager.default.removeItem(at: target.url)
            DecryptArtifactIndex.remove(outputName: target.name, in: Self.folderURL)
        }
        reload()
        NotificationCenter.default.post(name: Self.changeNotification, object: nil)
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
            .map { url -> DecryptedFileItem in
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
