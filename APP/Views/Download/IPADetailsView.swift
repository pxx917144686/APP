import ImageIO
import SwiftUI
import UIKit

private final class IconDecoder: @unchecked Sendable {
    private var source: Data?
    private var image: UIImage?

    func image(for data: Data?) -> UIImage? {
        guard let data else { return nil }
        if data != source {
            source = data
            image = Self.downsample(data)
        }
        return image
    }

    private static func downsample(_ data: Data) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 180
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

@MainActor
final class IPADetailsModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loading
        case failed(String, canRetry: Bool)
    }

    @Published private(set) var details: IPADetails?
    @Published private(set) var icon: UIImage?
    @Published private(set) var phase: Phase = .idle

    private var task: Task<Void, Never>?

    func load(url: URL) {
        cancel()
        guard FileManager.default.fileExists(atPath: url.path) else {
            details = nil
            icon = nil
            phase = .failed("detail_err_missing".localized, canRetry: false)
            return
        }

        phase = .loading
        let decoder = IconDecoder()
        task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                try await IPAInspector.inspect(url: url) { report in
                    await self.apply(report, icon: decoder.image(for: report.iconPNG))
                }
            } catch is CancellationError {
            } catch {
                await self.fail(error, url: url)
            }
        }
    }

    func loadBrief(url: URL) {
        cancel()
        guard FileManager.default.fileExists(atPath: url.path) else {
            details = nil
            icon = nil
            phase = .failed("detail_err_missing".localized, canRetry: false)
            return
        }

        phase = .loading
        details = nil
        icon = nil
        let decoder = IconDecoder()
        task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let report = try IPAInspector.brief(url: url)
                try Task.checkCancellation()
                await self.apply(report, icon: decoder.image(for: report.iconPNG))
            } catch is CancellationError {
            } catch {
                await self.fail(error, url: url)
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private func apply(_ report: IPADetails, icon image: UIImage?) {
        details = report
        if let image {
            icon = image
        }
        phase = .idle
    }

    private func fail(_ error: Error, url: URL) {
        details = nil
        icon = nil
        let missing = !FileManager.default.fileExists(atPath: url.path)
        let message: String
        if missing {
            message = "detail_err_missing".localized
        } else if (error as? IPAInspector.InspectionError) == .noPayload {
            message = "dc_err_no_binary".localized
        } else {
            message = error.localizedDescription
        }
        phase = .failed(message, canRetry: !missing)
    }
}

struct IPADetailsView: View {
    let ipaURL: URL
    let appName: String
    var storeIconURL: URL? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) var themeManager
    @StateObject private var model = IPADetailsModel()

    var body: some View {
        NavigationStack {
            Group {
                if let details = model.details {
                    content(details)
                } else if case .failed(let message, let canRetry) = model.phase {
                    errorState(message, canRetry: canRetry)
                } else {
                    loadingState
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            SoundEffects.play(.tap)
                            FileActivityPresenter.shared.presentSaveToFiles(fileURL: ipaURL)
                        } label: {
                            Label("save".localized, systemImage: "folder.badge.plus")
                        }

                        Button {
                            SoundEffects.play(.swoosh)
                            FileActivityPresenter.shared.presentShare(
                                fileURL: ipaURL,
                                subject: "share_ipa".localized
                            )
                        } label: {
                            Label("share".localized, systemImage: "square.and.arrow.up")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 16, weight: .medium))
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("back".localized) { dismiss() }
                        .font(.app(size: 15, weight: .semibold))
                }
            }
        }
        .task { model.load(url: ipaURL) }
        .onDisappear { model.cancel() }
    }

    private var title: String {
        if let name = model.details?.name, !name.isEmpty {
            return name
        }
        return appName
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .scaleEffect(1.1)
                .tint(themeManager.accentColor)
            Text("analyzing".localized)
                .font(.app(size: 13))
                .foregroundColor(themeManager.textSecondary)
            Text(ipaURL.lastPathComponent)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary.opacity(0.7))
                .lineLimit(1)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(_ message: String, canRetry: Bool) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30))
                .foregroundColor(ThemeManager.shared.statusWarning)
            Text(message)
                .font(.app(size: 13))
                .foregroundColor(themeManager.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if canRetry {
                Button("retry".localized) {
                    SoundEffects.play(.tap)
                    model.load(url: ipaURL)
                }
                .font(.app(size: 14, weight: .semibold))
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func content(_ details: IPADetails) -> some View {
        List {
            headerSection(details)
            basicsSection(details)
            if details.encryptedCount > 0 || details.hasSCInfo {
                encryptionSection(details)
            }
            if details.teamIdentifier != nil || !details.entitlements.isEmpty {
                signingSection(details)
            }
            if !details.components.isEmpty {
                componentsSection(details)
            }
            if !details.linkedLibraries.isEmpty {
                librariesSection(details)
            }
        }
        .listStyle(.insetGrouped)
.listRowBackground(Color.clear)
.glassListBackground()
.glassPresentationBackground()
    }

    private func headerSection(_ details: IPADetails) -> some View {
        Section {
            HStack(spacing: 14) {
                Group {
                    if let icon = model.icon {
                        Image(uiImage: icon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else if let storeIconURL {
                        ResourceImage(
                            url: storeIconURL,
                            pointSize: CGSize(width: 58, height: 58),
                            contentMode: .fill,
                            cornerRadius: 12
                        )
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(themeManager.fillSecondary)
                            .overlay(
                                Image(systemName: "app.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(themeManager.textSecondary)
                            )
                    }
                }
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(details.name)
                        .font(.app(size: 17, weight: .bold))
                        .lineLimit(1)
                    Text(details.bundleIdentifier)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Text("\(details.version) (\(details.buildNumber))")
                        .font(.app(size: 11, weight: .medium))
                        .foregroundColor(themeManager.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
        }
    }

    private func basicsSection(_ details: IPADetails) -> some View {
        Section {
            infoRow("detail_min_os".localized, details.minimumOS.isEmpty ? "—" : details.minimumOS)
            infoRow("detail_devices".localized,
                    details.deviceFamilies.isEmpty ? "—" : details.deviceFamilies.joined(separator: " · "))
            infoRow("detail_arch".localized,
                    details.architectures.isEmpty ? "—" : details.architectures.joined(separator: " · "))
            if details.ipaSize > 0 {
                infoRow("detail_ipa_size".localized, bytes(details.ipaSize))
            }
            infoRow("detail_size".localized, bytes(details.totalSize))
            infoRow("detail_files".localized, "\(details.fileCount)")
            infoRow("detail_binaries".localized, "\(details.binaryCount)")
        } header: {
            Text("detail_section_basics".localized)
                .foregroundStyle(themeManager.textSecondary)
        } footer: {
            if details.isScanning {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.6)
                        .frame(width: 12, height: 12)
                    Text("detail_scanning".localized(details.scannedFiles, details.scanTotal))
                }
                .font(.app(size: 11))
                .foregroundColor(themeManager.textSecondary)
            }
        }
    }

    private func encryptionSection(_ details: IPADetails) -> some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: details.isEncrypted ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 13))
                    .foregroundColor(details.isEncrypted ? ThemeManager.shared.statusWarning : ThemeManager.shared.statusSuccess)
                Text(details.isEncrypted ? "detail_encrypted".localized : "detail_plain".localized)
                    .font(.app(size: 13, weight: .medium))
                Spacer()
                Text("\(details.encryptedCount)/\(details.binaryCount)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(themeManager.textSecondary)
            }
            .listRowBackground(Color.clear)
            if details.hasSCInfo {
                infoRow("detail_scinfo".localized, "SC_Info ✓")
            }
        } header: {
            Text("detail_section_encryption".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private func signingSection(_ details: IPADetails) -> some View {
        Section {
            if let team = details.teamIdentifier {
                infoRow("detail_team".localized, team, mono: true)
            }
            if let profile = details.profileName {
                infoRow("detail_profile".localized, profile)
            }
            if let expiry = details.profileExpiry {
                HStack {
                    Text("detail_expiry".localized)
                        .font(.app(size: 13))
                    Spacer()
                    Text(expiry.formatted(date: .abbreviated, time: .omitted))
                        .font(.app(size: 12, weight: .medium))
                        .foregroundColor(expiry < Date() ? ThemeManager.shared.statusDanger : .secondary)
                }
                .listRowBackground(Color.clear)
            }
            if details.provisionedDevices > 0 {
                infoRow("detail_devices_count".localized, "\(details.provisionedDevices)")
            }

            if !details.entitlements.isEmpty {
                ForEach(details.entitlements) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.key)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(item.isHighlighted ? themeManager.accentForeground : .secondary)
                        Text(item.value)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.8))
                            .lineLimit(4)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 1)
                    .listRowBackground(Color.clear)
                }
            }
        } header: {
            Text("detail_section_signing".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private func componentsSection(_ details: IPADetails) -> some View {
        Section {
            ForEach(details.components) { component in
                HStack(spacing: 9) {
                    Image(systemName: component.kind.icon)
                        .font(.system(size: 12))
                        .foregroundColor(themeManager.accentForeground.opacity(0.85))
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(componentTitle(component))
                            .font(.app(size: 12, weight: .medium))
                            .lineLimit(1)
                        Text(component.kind.title)
                            .font(.app(size: 9, weight: .medium))
                            .foregroundColor(themeManager.textSecondary)
                    }

                    Spacer(minLength: 4)

                    if component.isEncrypted {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9))
                            .foregroundColor(ThemeManager.shared.statusWarning)
                    }

                    Text(bytes(component.size))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(themeManager.textSecondary)
                }
                .padding(.vertical, 1)
                .listRowBackground(Color.clear)
            }
        } header: {
            Text("detail_section_components".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private func librariesSection(_ details: IPADetails) -> some View {
        Section {
            ForEach(details.linkedLibraries, id: \.self) { library in
                Text(library)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(themeManager.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .listRowBackground(Color.clear)
            }
        } header: {
            Text("detail_section_libraries".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private func infoRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.app(size: 13))
            Spacer()
            Text(value)
                .font(.app(size: 12, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundColor(themeManager.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .listRowBackground(Color.clear)
    }

    private func componentTitle(_ component: IPADetails.Component) -> String {
        component.path == IPADetails.Component.mainBundle
            ? "detail_main_bundle".localized
            : shortName(component.path)
    }

    private func shortName(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}
