import SwiftUI

struct SourceFileViewerView: View {
    let path: String
    let ref: String

    private let service = SourceBrowserService.shared
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var phase: SourceLoadPhase<SourceFile> = .loading
    @State private var copied = false
    @State private var copiedGeneration = 0
    @State private var lineHeights: [CGFloat] = []

    private static let maxDisplayedLines = 4000

    private var fileName: String {
        (path as NSString).lastPathComponent
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                VStack(spacing: 10) {
                    ProgressView()
                    Text("source_browser_loading".localized)
                        .font(.app(size: 13))
                        .foregroundStyle(themeManager.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .failed(let message):
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(themeManager.textSecondary)
                    Text(message)
                        .font(.app(size: 13))
                        .foregroundStyle(themeManager.textSecondary)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await load() }
                    } label: {
                        Text("source_browser_retry".localized)
                            .font(.app(size: 14, weight: .semibold))
                            .foregroundStyle(themeManager.accentForeground)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(themeManager.accentColor.opacity(0.12)))
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .loaded(let file):
                content(for: file)
            }
        }
        .background {
            LiquidGlassBackdrop()
                .environment(themeManager)
        }
        .navigationTitle(fileName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if case .loaded(let file) = phase, file.kind == .text {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        copyAll(file)
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("source_browser_copy".localized)
                    .accessibilityValue(copied ? "source_browser_copied".localized : "")
                }
            }
            if case .loaded = phase {
                ToolbarItem(placement: .topBarTrailing) {
                    Link(destination: SourceBrowserService.fileWebURL(path: path, ref: ref)) {
                        Image(systemName: "safari")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("source_browser_open_github".localized)
                }
            }
        }
        .task(id: "\(ref)#\(path)") {
            await load()
        }
    }

    @ViewBuilder
    private func content(for file: SourceFile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            fileHeader(file)

            switch file.kind {
            case .text:
                textBody(file)
            case .image:
                imageBody(file)
            case .binary:
                binaryBody(file)
            }
        }
    }

    private func fileHeader(_ file: SourceFile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(themeManager.textSecondary)
                .textSelection(.enabled)

            HStack(spacing: 6) {
                Text(service.formattedSize(file.size))

                if file.kind == .text, let text = file.text {
                    let lineCount = text.split(separator: "\n", omittingEmptySubsequences: false).count
                    Text("source_browser_line_count".localized(lineCount))
                }

                Text(file.shortSha)

                Spacer()

                let ext = (path as NSString).pathExtension
                if !ext.isEmpty {
                    Text(ext.uppercased())
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(themeManager.accentForeground)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(themeManager.accentColor.opacity(0.12)))
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.accentColor.opacity(0.06))
    }

    private func textBody(_ file: SourceFile) -> some View {
        let lines = file.text.map { text -> [String] in
            var all = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if all.last?.isEmpty == true { all.removeLast() }
            return all
        } ?? []

        let displayLines = Array(lines.prefix(Self.maxDisplayedLines))
        let gutterWidth = CGFloat(max(2, String(lines.count).count)) * 7.5 + 10
        let highlighted = SourceSyntaxHighlighter.lines(
            text: displayLines.joined(separator: "\n"),
            fileName: fileName,
            isDark: colorScheme == .dark
        )

        return GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if lines.count > Self.maxDisplayedLines {
                            Text("source_browser_truncated".localized(Self.maxDisplayedLines))
                                .font(.app(size: 12, weight: .medium))
                                .foregroundStyle(ThemeManager.shared.statusWarning)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(ThemeManager.shared.statusWarning.opacity(0.08))
                                .id("source-file-truncation-banner")
                        }

                        ForEach(Array(highlighted.enumerated()), id: \.offset) { index, line in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(index + 1)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .frame(width: gutterWidth, alignment: .trailing)
                                    .frame(maxHeight: .infinity)
                                    .background(themeManager.subtleFill(0.04))

                                Text(line)
                                    .font(.system(size: 12, design: .monospaced))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                    .frame(height: Self.height(at: index, in: lineHeights))

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                    .padding(.vertical, 10)
                }
                .onAppear {
                    if lines.count > Self.maxDisplayedLines {
                        proxy.scrollTo("source-file-truncation-banner", anchor: .top)
                    }
                }
                .task(id: "\(ref)#\(path)#\(Int(geometry.size.width))") {
                    let key = SourceLineLayoutCache.key(
                        "\(ref)#\(path)#\(file.shortSha)",
                        width: geometry.size.width,
                        isDark: colorScheme == .dark
                    )
                    if let cached = SourceLineLayoutCache.cachedHeights(for: key, count: displayLines.count) {
                        await MainActor.run { lineHeights = cached }
                        return
                    }
                    let heights = await SourceLineLayoutCache.precompute(
                        displayLines,
                        font: .monospacedSystemFont(ofSize: 12, weight: .regular),
                        width: max(80, geometry.size.width - gutterWidth - 30),
                        key: key
                    )
                    await MainActor.run { lineHeights = heights }
                }
            }
        }
    }

    private static func height(at index: Int, in heights: [CGFloat]) -> CGFloat? {
        guard !heights.isEmpty, index < heights.count else { return nil }
        return heights[index]
    }

    private func imageBody(_ file: SourceFile) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                if let data = file.imageData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 14)
                } else {
                    Text("source_browser_binary_file".localized)
                        .font(.app(size: 13))
                        .foregroundStyle(themeManager.textSecondary)
                        .padding(.top, 60)
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func binaryBody(_ file: SourceFile) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "archivebox")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(themeManager.textSecondary)
            Text("source_browser_binary_file".localized)
                .font(.app(size: 13))
                .foregroundStyle(themeManager.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func copyAll(_ file: SourceFile) {
        UIPasteboard.general.string = file.text
        SoundEffects.play(.copy)
        copiedGeneration += 1
        let generation = copiedGeneration
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard generation == copiedGeneration else { return }
            copied = false
        }
    }

    private func load() async {
        phase = .loading
        do {
            phase = .loaded(try await service.fetchFile(path, ref: ref))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
