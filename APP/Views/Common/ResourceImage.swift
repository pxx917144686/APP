import NukeUI
import SwiftUI

struct ResourceImage: View {
    let url: URL?
    var pointSize: CGSize = CGSize(width: 52, height: 52)
    var contentMode: ContentMode = .fill
    var cornerRadius: CGFloat = 0
    var showsBorder: Bool = false
    var placeholderColor: Color?

    @EnvironmentObject private var themeManager: ThemeManager

    private var request: ImageRequest? {
        guard let url, !url.absoluteString.isEmpty else { return nil }
        return AppImagePipeline.request(url: url, pointSize: pointSize, contentMode: contentMode)
    }

    var body: some View {
        LazyImage(request: request) { state in
            ZStack {
                placeholderColor ?? themeManager.fillTertiary

                if let image = state.image {
                    image
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .highDynamicRange()
                        .hdrImageHighlight(headroom: themeManager.hdrColorEnabled ? 1 + themeManager.hdrStrength : 1,
                                           enabled: min(pointSize.width, pointSize.height) >= 96)
                        .transition(.opacity)
                } else if state.error != nil {
                    Image(systemName: "photo")
                        .font(.system(size: 18))
                        .foregroundStyle(themeManager.textSecondary)
                }
            }
            .shimmering(active: state.image == nil && state.error == nil)
            .animation(.easeInOut(duration: 0.22), value: state.image != nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            showsBorder
                ? RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Color(.separator).opacity(0.5), lineWidth: 0.5)
                : nil
        )
    }
}

private struct HighDynamicRangeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.allowedDynamicRange(.high)
        } else {
            content
        }
    }
}

extension View {
    func highDynamicRange() -> some View {
        modifier(HighDynamicRangeModifier())
    }
}
