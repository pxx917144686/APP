import SwiftUI
import UIKit

struct SigningIPAPickerSheet: View {
    let onPick: (URL) -> Void
    let onImportFile: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) var themeManager

    @State private var decryptedItems: [DecryptedFileItem] = []

    var body: some View {
        NavigationView {
            List {
                if decryptedItems.isEmpty {
                    emptyState
                } else {
                    ForEach(decryptedItems) { item in
                        Button {
                            onPick(item.url)
                            dismiss()
                        } label: {
                            DecryptedIPARow(item: item)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .glassListBackground()
            .glassPresentationBackground()
            .navigationTitle("sign_choose_ipa".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("cancel".localized) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onImportFile()
                        dismiss()
                    } label: {
                        Image(systemName: "doc.badge.plus")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { reloadDecrypted() }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.open.display")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(themeManager.textSecondary)
            Text("sign_ipa_decrypted_empty".localized)
                .font(.app(size: 12, weight: .semibold))
            Text("sign_ipa_decrypted_hint".localized)
                .font(.app(size: 9.5))
                .foregroundStyle(themeManager.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                onImportFile()
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.badge.plus")
                    Text("sign_from_files".localized)
                }
                .font(.app(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(themeManager.accentColor)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func reloadDecrypted() {
        let manager = FileManager.default
        let folder = DecryptedFilesView.folderURL
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let urls = (try? manager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        )) ?? []
        let artifacts = DecryptArtifactIndex.load(in: folder)
        let artifactMap = Dictionary(artifacts.map { ($0.outputName, $0) }) { first, _ in first }
        decryptedItems = urls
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

private struct DecryptedIPARow: View {
    @Environment(ThemeManager.self) var themeManager
    let item: DecryptedFileItem
    @State private var icon: UIImage?

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if let icon {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "lock.open.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                }
            }
            .frame(width: 34, height: 34)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(themeManager.accentColor.opacity(icon == nil ? 0.12 : 0))
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onAppear(perform: loadIcon)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.displayName)
                        .font(.app(size: 14, weight: .semibold))
                        .foregroundStyle(themeManager.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if item.isPartial {
                        Text("sign_ipa_partial".localized)
                            .font(.app(size: 7, weight: .bold))
                            .foregroundStyle(ThemeManager.shared.statusWarning)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(ThemeManager.shared.statusWarning.opacity(0.12)))
                    }
                }
                Text("\(item.sizeText) · \(item.dateText)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func loadIcon() {
        if let cached = SigningHistoryIconStore.shared.cachedImage(for: item.url) {
            icon = cached
            return
        }
        SigningHistoryIconStore.shared.image(for: item.url) { image in
            icon = image
        }
    }
}

struct CertificateImportSheet: View {
    let fileName: String
    let onImport: (String, String) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) var themeManager

    @State private var password = ""
    @State private var displayName = ""
    @State private var errorMessage: String?
    @State private var isWorking = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "key.horizontal.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(themeManager.accentForeground)
                            .frame(width: 38, height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(themeManager.accentColor.opacity(0.12))
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fileName)
                                .font(.app(size: 13, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("sign_import_cert_hint".localized)
                                .font(.app(size: 10))
                                .foregroundStyle(themeManager.textSecondary)
                        }
                    }

                    field(title: "sign_p12_password".localized, placeholder: "sign_p12_password_placeholder".localized) {
                        SecureField("sign_p12_password_placeholder".localized, text: $password)
                            .textContentType(.password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    field(title: "sign_p12_display_name".localized, placeholder: "sign_p12_display_name_placeholder".localized) {
                        TextField("sign_p12_display_name_placeholder".localized, text: $displayName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.app(size: 11))
                            .foregroundStyle(ThemeManager.shared.statusDanger)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        importCertificate()
                    } label: {
                        HStack(spacing: 6) {
                            if isWorking {
                                ProgressView()
                                    .progressViewStyle(.circular)
                                    .tint(.white)
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "checkmark.seal.fill")
                            }
                            Text("sign_import_action".localized)
                        }
                        .font(.app(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [themeManager.accentColor.hdrAccent, themeManager.accentColor.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                }
                .padding(16)
            }
            .background {
                LiquidGlassBackdrop()
                    .environment(themeManager)
            }
            .navigationTitle("sign_import_cert_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("cancel".localized) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .presentationDetents([.medium])
    }

    private func field<Content: View>(title: String, placeholder: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.app(size: 10, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)
            content()
                .font(.app(size: 14))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .themedGlassCard(cornerRadius: 12)
        }
    }

    private func importCertificate() {
        isWorking = true
        errorMessage = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            do {
                try onImport(password, displayName)
                isWorking = false
                dismiss()
            } catch {
                isWorking = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
