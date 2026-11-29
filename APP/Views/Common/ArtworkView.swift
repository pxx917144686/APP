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
    var isPreview: Bool = false
    var onImageLoaded: ((UIImage) -> Void)?

    @EnvironmentObject private var themeManager: ThemeManager
    @State private var loadedImage: UIImage?
    @State private var previewImage: UIImage?
    @State private var isLoading = false
    @State private var hasFailed = false
    @State private var loadTask: Task<Void, Never>?

    private var fullRequest: ImageRequest? {
        guard let url else { return nil }
        return AppImagePipeline.request(url: url, pointSize: pointSize, contentMode: contentMode)
    }

    private var previewRequest: ImageRequest? {
        guard let url else { return nil }
        return AppImagePipeline.previewRequest(url: url)
    }

    var body: some View {
        ZStack {
            placeholderBackground

            if let image = loadedImage ?? previewImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(aspectRatio, contentMode: contentMode)
                    .opacity(isLoading && loadedImage == nil ? 0 : 1)
                    .animation(loadingAnimation ? .easeInOut(duration: 0.2) : nil, value: isLoading)
            }

            if isLoading && loadingAnimation && !isPreview && loadedImage == nil && previewImage == nil {
                LoadingPlaceholderView()
                    .transition(.opacity)
            }

            if hasFailed {
                FailedPlaceholderView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .cornerRadius(cornerRadius)
        .overlay(
            showsBorder ? RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color(.separator).opacity(0.5), lineWidth: 0.5) : nil
        )
        .onAppear {
            loadImage()
        }
        .onDisappear {
            loadTask?.cancel()
        }
        .onChange(of: url) { _, _ in
            loadedImage = nil
            previewImage = nil
            hasFailed = false
            loadTask?.cancel()
            loadImage()
        }
        .onChange(of: isPreview) { _, newValue in
            if !newValue && previewImage != nil && loadedImage == nil {
                loadFullQualityImage()
            }
        }
    }

    @ViewBuilder
    private var placeholderBackground: some View {
        if let color = placeholderColor {
            color
        } else {
            themeManager.fillTertiary
        }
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

        if isPreview {
            if let previewRequest, let preview = AppImagePipeline.cachedImage(for: previewRequest) {
                previewImage = preview
                return
            }

            isLoading = true
            hasFailed = false

            loadTask = Task {
                let image = await AppImagePipeline.loadImage(for: previewRequest ?? fullRequest)
                await MainActor.run {
                    isLoading = false
                    if let image = image {
                        previewImage = image
                    } else {
                        hasFailed = true
                    }
                }
            }
        } else {
            if let previewRequest, let preview = AppImagePipeline.cachedImage(for: previewRequest) {
                previewImage = preview
            }

            loadFullQualityImage()
        }
    }

    private func loadFullQualityImage() {
        guard let fullRequest else { return }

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
                    previewImage = nil
                    onImageLoaded?(image)
                } else if previewImage == nil {
                    hasFailed = true
                }
            }
        }
    }
}

private struct LoadingPlaceholderView: View {
    @State private var isAnimating = false
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        ZStack {
            themeManager.fillTertiary

            LinearGradient(
                colors: [
                    themeManager.fillTertiary,
                    themeManager.fillSecondary,
                    themeManager.fillTertiary
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .mask(
                Rectangle()
                    .offset(x: isAnimating ? 300 : -300)
            )
            .animation(
                .linear(duration: 1.2).repeatForever(autoreverses: false),
                value: isAnimating
            )
        }
        .onAppear {
            isAnimating = true
        }
        .onDisappear {
            isAnimating = false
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
