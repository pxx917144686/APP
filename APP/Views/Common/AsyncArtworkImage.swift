import SwiftUI
import UIKit

struct AsyncArtworkImage: View {
    let source: UIImage
    let spec: RasterSpec

    @Environment(\.displayScale) private var displayScale
    @State private var rasterized: CGImage?

    var body: some View {
        Group {
            if let rasterized {
                Image(decorative: rasterized, scale: displayScale)
                    .resizable()
            } else {
                fallback
            }
        }
        .task(id: spec.key) {
            if let hit = AsyncRasterizer.cached(spec.key) {
                rasterized = hit
                return
            }
            AsyncRasterizer.rasterize(image: source, spec: spec) { image in
                rasterized = image
            }
        }
    }

    @ViewBuilder
    private var fallback: some View {
        Image(uiImage: source)
            .resizable()
            .aspectRatio(spec.aspectRatio, contentMode: spec.contentMode)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous))
            .overlay {
                if spec.borderWidth > 0 {
                    RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
                        .stroke(
                            Color(cgColor: spec.borderColor ?? UIColor.separator.cgColor),
                            lineWidth: spec.borderWidth
                        )
                }
            }
    }
}
