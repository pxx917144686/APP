import SwiftUI
import LocalAuthentication

struct SigningHistoryViewState: BindableState {
    var activeRecord: SigningHistoryRecord?
    var shareFile: ShareFile?
    var isInstalling = false
    var hiddenUnlocked = false
    var isMultiSelecting = false
    var selectedRecordIDs: Set<UUID> = []
    var isConfirmingBatchDelete = false
}

enum SigningHistoryViewAction {
    case select(SigningHistoryRecord)
    case clearSelection
    case startMultiSelect
    case stopMultiSelect
    case toggleSelection(SigningHistoryRecord)
    case selectAll(Set<UUID>)
    case requestBatchDelete
    case cancelBatchDelete
    case confirmBatchDelete
    case share(SigningHistoryRecord)
    case clearShare
    case install(SigningHistoryRecord)
    case delete(SigningHistoryRecord)
    case toggleHidden(SigningHistoryRecord)
    case toggleVault
}

@MainActor
final class SigningHistoryViewModel: StateStoreViewModel<SigningHistoryViewState, SigningHistoryViewAction> {
    private let store: SigningHistoryStore

    init(store: SigningHistoryStore) {
        self.store = store
        super.init(initialViewState: SigningHistoryViewState())
    }

    convenience init() {
        self.init(store: .shared)
    }

    override func process(viewAction: SigningHistoryViewAction) {
        switch viewAction {
        case .select(let record):
            SoundEffects.play(.knock)
            state.activeRecord = record
        case .clearSelection:
            state.activeRecord = nil
        case .startMultiSelect:
            state.isMultiSelecting = true
            state.selectedRecordIDs.removeAll()
            state.isConfirmingBatchDelete = false
        case .stopMultiSelect:
            state.isMultiSelecting = false
            state.selectedRecordIDs.removeAll()
            state.isConfirmingBatchDelete = false
        case .toggleSelection(let record):
            guard state.isMultiSelecting else { return }
            SoundEffects.play(.tick)
            if state.selectedRecordIDs.contains(record.id) {
                state.selectedRecordIDs.remove(record.id)
            } else {
                state.selectedRecordIDs.insert(record.id)
            }
        case .selectAll(let ids):
            guard state.isMultiSelecting else { return }
            state.selectedRecordIDs = ids
        case .requestBatchDelete:
            guard state.isMultiSelecting, !state.selectedRecordIDs.isEmpty else { return }
            SoundEffects.play(.warning)
            state.isConfirmingBatchDelete = true
        case .cancelBatchDelete:
            state.isConfirmingBatchDelete = false
        case .confirmBatchDelete:
            state.isConfirmingBatchDelete = false
            deleteSelected()
        case .share(let record):
            SoundEffects.play(.swoosh)
            state.shareFile = ShareFile(url: store.outputURL(for: record))
        case .clearShare:
            state.shareFile = nil
        case .install(let record):
            install(record)
        case .delete(let record):
            delete(record)
        case .toggleHidden(let record):
            SoundEffects.play(.tick)
            store.setHidden(record, hidden: record.isHidden != true)
        case .toggleVault:
            toggleVault()
        }
    }

    private func install(_ record: SigningHistoryRecord) {
        let url = store.outputURL(for: record)
        guard let info = try? SigningIPAInfo.read(url: url) else {
            presentError("sign_err_invalid_ipa".localized)
            return
        }
        guard info.bundleIdentifier != Bundle.main.bundleIdentifier else {
            presentError("sign_history_install_self".localized, title: "sign_install_self_title".localized)
            return
        }
        state.isInstalling = true
        Task { @MainActor in
            do {
                try await SigningInstaller.install(ipaURL: url)
                state.isInstalling = false
                SoundEffects.play(.unlock)
                TopBannerPresenter.shared.show(TopBanner(
                    message: "sign_install_handed_off".localized,
                    systemImage: "checkmark.seal.fill"
                ))
            } catch {
                state.isInstalling = false
                presentError(error.localizedDescription)
            }
        }
    }

    private func delete(_ record: SigningHistoryRecord) {
        IslandGenie.swallow(id: "sign-history-\(record.id)", cornerRadius: 12)
        guard store.delete(record) else {
            presentError("sign_history_delete_failed".localized)
            return
        }
        SoundEffects.play(.swipe)
    }

    private func deleteSelected() {
        let selectedIDs = state.selectedRecordIDs
        let records = store.records.filter { selectedIDs.contains($0.id) }
        var failed = 0
        for record in records where !store.delete(record) {
            failed += 1
        }
        state.isMultiSelecting = false
        state.selectedRecordIDs.removeAll()
        SoundEffects.play(.swipe)
        if failed > 0 {
            presentError("sign_history_delete_failed".localized)
        }
    }

    private func toggleVault() {
        if state.hiddenUnlocked {
            state.hiddenUnlocked = false
            return
        }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            presentError(
                error?.localizedDescription ?? "sign_history_auth_unavailable_hint".localized,
                title: "sign_history_auth_unavailable".localized
            )
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "sign_history_hidden_auth_reason".localized) { success, error in
            Task { @MainActor in
                if success {
                    self.state.hiddenUnlocked = true
                } else {
                    self.presentError(
                        error?.localizedDescription ?? "sign_history_auth_failed_hint".localized,
                        title: "sign_history_auth_failed".localized
                    )
                }
            }
        }
    }

    private func presentError(_ message: String, title: String? = nil) {
        AppPresenter.shared.present(alert: AppAlert(
            title: title ?? "sign_error_title".localized,
            message: message
        ))
    }
}

struct SigningHistoryView: View {
    var onRefresh: (SigningHistoryRecord) -> Void = { _ in }

    @ObservedObject private var store = SigningHistoryStore.shared
    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appViewFactory) private var appViewFactory

    @StateObject private var model = SigningHistoryViewModel()
    @AppStorage("signing.strictHiddenLibrary") private var strictHiding = false
    @State private var query = ""

    var body: some SwiftUI.View {
        ZStack {
                LiquidGlassBackdrop()
                    .environmentObject(themeManager)

                if store.records.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            if !hiddenRecords.isEmpty {
                                notchVault
                            }
                            summary
                            if model.state.isMultiSelecting {
                                selectionBar
                            }
                            if filteredRegularRecords.isEmpty && !trimmedQuery.isEmpty {
                                Text("no_result".localized)
                                    .font(.app(size: 12))
                                    .foregroundStyle(themeManager.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.vertical, 18)
                            }
                            ForEach(filteredRegularRecords) { record in
                                recordRow(record)
                            }
                            if model.state.hiddenUnlocked, !filteredHiddenRecords.isEmpty {
                                Text("sign_history_hidden_title".localized)
                                    .font(.app(size: 9, weight: .bold))
                                    .foregroundStyle(themeManager.textSecondary)
                                    .tracking(0.5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 4)
                                ForEach(filteredHiddenRecords) { record in
                                    recordRow(record)
                                }
                            }
                        }
                        .padding(16)
                        .padding(.bottom, 30)
                    }
                    .scrollEdgeFade(top: 14, bottom: 24)
                    .swipeActionsContainerIfAvailable()
                }
            }
            .navigationTitle("sign_history_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarHidden(false)
        .onAppear {
            store.refresh()
        }
        .sheet(item: Binding(
            get: { model.state.shareFile },
            set: { if $0 == nil { model.send(viewAction: .clearShare) } }
        )) { file in
            ActivityView(items: [file.url])
        }
        .confirmationDialog(
            model.state.activeRecord?.displayName ?? "",
            isPresented: Binding(
                get: { model.state.activeRecord != nil },
                set: { if !$0 { model.send(viewAction: .clearSelection) } }
            ),
            presenting: model.state.activeRecord
        ) { record in
            if store.hasRetainedSource(for: record) {
                Button("sign_history_refresh".localized) {
                    onRefresh(record)
                    dismiss()
                }
            }
            if store.fileExists(for: record) {
                Button("sign_install".localized) {
                    model.send(viewAction: .install(record))
                }
                Button("sign_share".localized) {
                    model.send(viewAction: .share(record))
                }
            }
            Button("sign_delete".localized, role: .destructive) {
                model.send(viewAction: .delete(record))
            }
        } message: { record in
            Text(store.fileExists(for: record) ? record.outputName : "sign_history_file_missing".localized)
        }
        .confirmationDialog(
            String(format: "sign_history_delete_selected".localized, model.state.selectedRecordIDs.count),
            isPresented: Binding(
                get: { model.state.isConfirmingBatchDelete },
                set: { if !$0 { model.send(viewAction: .cancelBatchDelete) } }
            )
        ) {
            Button("sign_delete".localized, role: .destructive) {
                model.send(viewAction: .confirmBatchDelete)
            }
        } message: {
            Text("sign_history_delete_selected_message".localized)
        }
    }

    private var regularRecords: [SigningHistoryRecord] {
        store.records.filter { $0.isHidden != true }
    }

    private var hiddenRecords: [SigningHistoryRecord] {
        store.records.filter { $0.isHidden == true }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredRegularRecords: [SigningHistoryRecord] {
        regularRecords.filter(matches)
    }

    private var filteredHiddenRecords: [SigningHistoryRecord] {
        hiddenRecords.filter(matches)
    }

    private func matches(_ record: SigningHistoryRecord) -> Bool {
        let keyword = trimmedQuery
        guard !keyword.isEmpty else { return true }
        if record.displayName.localizedStandardContains(keyword) { return true }
        if record.bundleId.localizedStandardContains(keyword) { return true }
        if record.version.localizedStandardContains(keyword) { return true }
        if record.outputName.localizedStandardContains(keyword) { return true }
        if let profile = record.profileName, profile.localizedStandardContains(keyword) { return true }
        if let certificate = record.certificateName, certificate.localizedStandardContains(keyword) { return true }
        return false
    }

    private var visibleIDs: Set<UUID> {
        let records = filteredRegularRecords + (model.state.hiddenUnlocked ? filteredHiddenRecords : [])
        return Set(records.map(\.id))
    }

    private var selectionBar: some SwiftUI.View {
        HStack(spacing: 8) {
            Button {
                if model.state.selectedRecordIDs.count == visibleIDs.count && !visibleIDs.isEmpty {
                    model.send(viewAction: .selectAll(Set()))
                } else {
                    model.send(viewAction: .selectAll(visibleIDs))
                }
            } label: {
                Text("select_all".localized)
            }
            Spacer()
            Text(String(format: "selected_count".localized, String(model.state.selectedRecordIDs.count)))
                .font(.app(size: 10, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)
        }
        .font(.app(size: 11, weight: .semibold))
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .themedGlassCard(cornerRadius: 10)
    }

    private var notchVault: some SwiftUI.View {
        Button {
            model.send(viewAction: .toggleVault)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.black)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                Text(model.state.hiddenUnlocked ? "sign_history_hidden_unlocked".localized : "sign_history_hidden_vault".localized)
                    .font(.app(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text(strictHiding && !model.state.hiddenUnlocked ? "•••" : String(format: "sign_history_hidden_count".localized, hiddenRecords.count))
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
                Image(systemName: model.state.hiddenUnlocked ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.65))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(Color.black)
            )
            .overlay(
                Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var summary: some SwiftUI.View {
        let displayedCount = trimmedQuery.isEmpty
            ? store.records.count
            : filteredRegularRecords.count + (model.state.hiddenUnlocked ? filteredHiddenRecords.count : 0)
        return HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(themeManager.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "sign_history_records".localized, displayedCount))
                    .font(.app(size: 12, weight: .semibold))
                Text(String(format: "sign_history_size".localized, byteText(store.totalBytes)))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
            }
            Spacer()
            if model.state.isInstalling {
                ProgressView()
                    .scaleEffect(0.8)
                    .tint(themeManager.accentColor)
            }
        }
        .padding(11)
        .themedGlassCard(cornerRadius: 12)
    }

    private func recordRow(_ record: SigningHistoryRecord) -> some SwiftUI.View {
        appViewFactory.signingHistoryRow(SigningHistoryRowOptions(
            record: record,
            isAvailable: store.fileExists(for: record),
            hasRetainedSource: store.hasRetainedSource(for: record),
            accentColor: themeManager.accentColor,
            isMultiSelecting: model.state.isMultiSelecting,
            isSelected: model.state.selectedRecordIDs.contains(record.id),
            onSelect: { model.send(viewAction: .select(record)) },
            onToggleSelection: { model.send(viewAction: .toggleSelection(record)) },
            onToggleHidden: { model.send(viewAction: .toggleHidden(record)) },
            onDelete: { model.send(viewAction: .delete(record)) },
            onInstall: { model.send(viewAction: .install(record)) },
            onShare: { model.send(viewAction: .share(record)) }
        ))
        .islandGenieAnchor("sign-history-\(record.id)", cornerRadius: 12)
    }

    private var emptyState: some SwiftUI.View {
        VStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(themeManager.textSecondary)
            Text("sign_history_empty".localized)
                .font(.app(size: 13, weight: .semibold))
        }
        .padding(30)
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
