import SwiftUI
import UIKit

struct SigningHistoryRow: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var icon: UIImage?
    let options: SigningHistoryRowOptions

    var body: some View {
        Button {
            if options.isMultiSelecting {
                options.onToggleSelection()
            } else {
                options.onSelect()
            }
        } label: {
            HStack(spacing: 8) {
                if options.isMultiSelecting {
                    Image(systemName: options.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(options.isSelected ? options.accentColor : .secondary)
                        .frame(width: 20)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        appIconView

                        VStack(alignment: .leading, spacing: 2) {
                            Text(options.record.displayName)
                                .font(.app(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Text(options.record.bundleId.isEmpty ? options.record.outputName : options.record.bundleId)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer(minLength: 4)

                        if options.hasRetainedSource {
                            Text("sign_history_source_ready".localized)
                                .font(.app(size: 7.5, weight: .semibold))
                                .foregroundStyle(.green)
                        }
                        if options.isAvailable {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.tertiary)
                        } else {
                            Text("sign_history_file_missing".localized)
                                .font(.app(size: 8, weight: .semibold))
                                .foregroundStyle(.red)
                        }
                    }

                    HStack(spacing: 8) {
                        if !options.record.version.isEmpty {
                            meta("v\(options.record.version)")
                        }
                        meta(options.record.date.formatted(date: .abbreviated, time: .shortened))
                        if let profile = options.record.profileName {
                            meta(profile, limit: 18)
                        }
                    }

                    if let certificate = options.record.certificateName, !certificate.isEmpty {
                        Text(certificate)
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(10)
            .themedGlassCard(cornerRadius: 12, shadow: false)
            .overlay {
                if options.isMultiSelecting && options.isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(options.accentColor.opacity(0.12))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        options.isMultiSelecting && options.isSelected ? options.accentColor.opacity(0.45) : themeManager.subtleFill(0.06),
                        lineWidth: options.isMultiSelecting && options.isSelected ? 1 : 0.5
                    )
            )
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !options.isMultiSelecting {
                if options.isAvailable {
                    Button {
                        options.onShare()
                    } label: {
                        Label("sign_share".localized, systemImage: "square.and.arrow.up")
                    }
                    .tint(.blue)

                    Button {
                        options.onInstall()
                    } label: {
                        Label("sign_install".localized, systemImage: "arrow.down.app.fill")
                    }
                    .tint(.green)
                }

                Button(role: .destructive) {
                    options.onDelete()
                } label: {
                    Label("sign_delete".localized, systemImage: "trash")
                }
            }
        }
        .revealOnAppear(delay: 0.02, offset: 6)
        .contextMenu {
            if !options.isMultiSelecting {
                Button(action: options.onToggleHidden) {
                    Label(
                        options.record.isHidden == true ? "sign_history_unhide".localized : "sign_history_hide".localized,
                        systemImage: options.record.isHidden == true ? "eye" : "eye.slash"
                    )
                }
                Button(role: .destructive, action: options.onDelete) {
                    Label("sign_delete".localized, systemImage: "trash")
                }
            }
        }
    }

    private var appIconView: some View {
        ZStack {
            if let icon {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "app.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(options.accentColor)
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(options.accentColor.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(options.accentColor.opacity(0.14), lineWidth: 0.5)
        )
        .animation(.easeOut(duration: 0.22), value: icon)
        .onAppear(perform: loadIcon)
        .onChange(of: options.record.outputName) { _, _ in
            icon = nil
            loadIcon()
        }
    }

    private func loadIcon() {
        let url = SigningHistoryStore.shared.outputURL(for: options.record)
        if let cached = SigningHistoryIconStore.shared.cachedImage(for: url) {
            icon = cached
            return
        }
        SigningHistoryIconStore.shared.image(for: url) { image in
            icon = image
        }
    }

    private func meta(_ text: String, limit: Int = 40) -> some View {
        Text(text)
            .font(.system(size: 8, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: CGFloat(limit) * 5, alignment: .leading)
    }
}
