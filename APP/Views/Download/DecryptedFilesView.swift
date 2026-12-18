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
    @State private var searchQuery = ""
    @State private var sortKey: DecryptedSortKey = .time

    static var folderURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Decrypted", isDirectory: true)
    }

    /// 搜索过滤 + 排序后的展示列表
    private var displayItems: [DecryptedFileItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = q.isEmpty
            ? items
            : items.filter {
                $0.displayName.lowercased().contains(q)
                    || $0.name.lowercased().contains(q)
                    || ($0.evidenceText ?? "").lowercased().contains(q)
            }
        switch sortKey {
        case .time: return filtered // reload 已按时间排序
        case .name: return filtered.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        case .size: return filtered.sorted { $0.size > $1.size }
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
            VStack(spacing: 0) {
                // 玻璃分层搜索：过滤文件名/大小/证据串，选中即分享
                GlassSearch(
                    label: "dc_search".localized,
                    placeholder: "dc_search_ph".localized,
                    layers: filesLayer,
                    limit: 6
                )
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 2)

                list
            }
        }
    }

    private var filesLayer: [GlassSearchLayer] {
        [
            GlassSearchLayer(
                value: "files",
                label: "decrypted_files_title".localized,
                icon: "shippingbox",
                items: items.map { item in
                    GlassSearchItem(
                        value: item.id,
                        label: item.displayName,
                        description: item.sizeText,
                        keywords: [item.name, item.evidenceText ?? ""]
                    )
                }
            )
        ]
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
        // 用 alert：居中弹出，位置确定（同下载页修复）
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
                IslandGenie.swallow(id: "decrypted-\(target.id)", cornerRadius: 10)
                try? FileManager.default.removeItem(at: target.url)
                reload()
                NotificationCenter.default.post(name: NSNotification.Name("DecryptedFilesChanged"), object: nil)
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
    }

    // MARK: - 头部：计数鼓轮 + 总大小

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

    // MARK: - 工具条 trailing：排序子菜单 + 清理 PARTIAL 的玻璃菜单 + 返回

    private var trailingControls: some View {
        HStack(spacing: 10) {
            GlassMenu(actions: [
                GlassMenuAction(
                    id: "sort",
                    label: "dc_sort_title".localized,
                    icon: "arrow.up.arrow.down",
                    children: DecryptedSortKey.allCases.map { key in
                        GlassMenuAction(id: key.rawValue, label: key.title) {
                            sortKey = key
                        }
                    }
                ),
                GlassMenuAction(id: "clean", label: "dc_clean_partial".localized, icon: "trash", destructive: true) {
                    cleanPartials()
                },
            ])

            Button("back".localized) { dismiss() }
                .font(.app(size: 15, weight: .semibold))
        }
    }

    private func cleanPartials() {
        SoundEffects.play(.warning)
        let partials = items.filter { $0.isPartial }
        for item in partials {
            IslandGenie.swallow(id: "decrypted-\(item.id)", cornerRadius: 10)
            try? FileManager.default.removeItem(at: item.url)
        }
        if !partials.isEmpty {
            ToastCenter.shared.show(
                "dc_clean_done".localized,
                description: "dc_clean_partial_desc".localized(partials.count),
                icon: "trash",
                tint: .orange
            )
        }
        reload()
        NotificationCenter.default.post(name: NSNotification.Name("DecryptedFilesChanged"), object: nil)
    }

    // MARK: - 空态：透镜网格 + 去解密工具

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

    // MARK: - 行：玻璃下拉菜单（重命名/分享/删除）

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

            GlassMenu(actions: [
                GlassMenuAction(id: "rename", label: "dc_rename".localized, icon: "pencil") {
                    beginRename(item)
                },
                GlassMenuAction(id: "share", label: "share".localized, icon: "square.and.arrow.up") {
                    SoundEffects.play(.swoosh)
                    shareItem = ShareFile(url: item.url)
                },
                GlassMenuAction(id: "delete", label: "delete".localized, icon: "trash", destructive: true) {
                    SoundEffects.play(.warning)
                    pendingDelete = item
                },
            ])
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

    // MARK: - 重命名（GlassInput + 空名抖动）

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
            SoundEffects.play(.rise)
            Haptics.soft()
            renameTarget = nil
            renameText = ""
            renameError = nil
            reload()
            NotificationCenter.default.post(name: NSNotification.Name("DecryptedFilesChanged"), object: nil)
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

    // MARK: - 数据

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
