import Nuke
import SwiftUI

struct ArtworkView: View {
    let url: URL?
    var pointSize: CGSize = CGSize(width: 140, height: 250)
    var placeholderColor: Color?
    var aspectRatio: CGFloat?
    var contentMode: ContentMode = .fill
    var cornerRadius: CGFloat = 0
    var showsBorder: Bool = false
    var loadingAnimation: Bool = true
    var onImageLoaded: ((UIImage) -> Void)?

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.displayScale) private var displayScale
    @State private var loadedImage: UIImage?
    @State private var isLoading = false
    @State private var hasFailed = false
    @State private var loadTask: Task<Void, Never>?

    init(
        url: URL?,
        pointSize: CGSize = CGSize(width: 140, height: 250),
        placeholderColor: Color? = nil,
        aspectRatio: CGFloat? = nil,
        contentMode: ContentMode = .fill,
        cornerRadius: CGFloat = 0,
        showsBorder: Bool = false,
        loadingAnimation: Bool = true,
        onImageLoaded: ((UIImage) -> Void)? = nil
    ) {
        self.url = url
        self.pointSize = pointSize
        self.placeholderColor = placeholderColor
        self.aspectRatio = aspectRatio
        self.contentMode = contentMode
        self.cornerRadius = cornerRadius
        self.showsBorder = showsBorder
        self.loadingAnimation = loadingAnimation
        self.onImageLoaded = onImageLoaded

        if let url {
            let request = AppImagePipeline.request(url: url, pointSize: pointSize, contentMode: contentMode)
            _loadedImage = State(initialValue: AppImagePipeline.cachedImage(for: request))
        }
    }

    private var fullRequest: ImageRequest? {
        guard let url else { return nil }
        return AppImagePipeline.request(url: url, pointSize: pointSize, contentMode: contentMode)
    }

    var body: some View {
        Group {
            if cornerRadius > 0 && !themeManager.hdrColorEnabled {
                bakedBody
            } else {
                plainBody
            }
        }
        .onAppear {
            loadImage()
        }
        .onDisappear {
            loadTask?.cancel()
        }
        .onChange(of: url) { _, _ in
            loadedImage = nil
            hasFailed = false
            loadTask?.cancel()
            loadImage()
        }
    }

    private var bakedBody: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(placeholderFill)

            if let image = loadedImage {
                AsyncArtworkImage(source: image, spec: rasterSpec(for: image))
                    .animation(loadingAnimation ? .easeInOut(duration: 0.2) : nil, value: isLoading)
            }

            if isLoading && loadingAnimation && loadedImage == nil {
                LoadingPlaceholderView()
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .transition(.opacity)
            }

            if hasFailed {
                FailedPlaceholderView()
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var plainBody: some View {
        ZStack {
            placeholderBackground

            if let image = loadedImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(aspectRatio, contentMode: contentMode)
                    .allowedDynamicRange(.high)
                    .hdrImageHighlight(headroom: themeManager.hdrColorEnabled ? 1 + themeManager.hdrStrength : 1,
                                       enabled: min(pointSize.width, pointSize.height) >= 96)
                    .animation(loadingAnimation ? .easeInOut(duration: 0.2) : nil, value: isLoading)
            }

            if isLoading && loadingAnimation && loadedImage == nil {
                LoadingPlaceholderView()
                    .transition(.opacity)
            }

            if hasFailed {
                FailedPlaceholderView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(ArtworkClip(cornerRadius: cornerRadius))
        .overlay(
            showsBorder ? RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color(.separator).opacity(0.5), lineWidth: 0.5) : nil
        )
    }

    private var placeholderFill: Color {
        placeholderColor ?? themeManager.fillTertiary
    }

    private func rasterSpec(for image: UIImage) -> RasterSpec {
        let borderWidth: CGFloat = showsBorder ? 0.5 : 0
        let borderColor = showsBorder ? UIColor.separator.withAlphaComponent(0.5).cgColor : nil
        let identity = String(describing: ObjectIdentifier(image))
        let key = [
            identity,
            "\(Int(pointSize.width.rounded()))x\(Int(pointSize.height.rounded()))",
            "\(displayScale)",
            "\(cornerRadius)",
            "\(borderWidth)",
            contentMode == .fill ? "fill" : "fit",
            "\(aspectRatio ?? 0)",
            themeManager.isDarkMode ? "dark" : "light"
        ].joined(separator: "|")

        return RasterSpec(
            key: key,
            pointSize: pointSize,
            scale: displayScale,
            cornerRadius: cornerRadius,
            borderWidth: borderWidth,
            borderColor: borderColor,
            contentMode: contentMode,
            aspectRatio: aspectRatio
        )
    }

    @ViewBuilder
    private var placeholderBackground: some View {
        placeholderFill
    }

    private func loadImage() {
        guard let fullRequest else {
            hasFailed = true
            return
        }

        if let cached = AppImagePipeline.cachedImage(for: fullRequest) {
            loadedImage = cached
            isLoading = false
            onImageLoaded?(cached)
            return
        }

        isLoading = true
        hasFailed = false

        loadTask?.cancel()

        loadTask = Task {
            let image = await AppImagePipeline.loadImage(for: fullRequest)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                isLoading = false
                if let image = image {
                    loadedImage = image
                    onImageLoaded?(image)
                } else {
                    hasFailed = true
                }
            }
        }
    }
}

private struct LoadingPlaceholderView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        ZStack {
            themeManager.fillTertiary

            Image(systemName: "photo")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(themeManager.textTertiary.opacity(0.35))
        }
    }
}

private struct FailedPlaceholderView: View {
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        ZStack {
            themeManager.fillTertiary

            Image(systemName: "photo")
                .font(.system(size: 20))
                .foregroundColor(themeManager.textSecondary)
        }
    }
}

private struct ArtworkClip: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if cornerRadius > 0 {
            content.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content.clipped()
        }
    }
}
