import SwiftUI

struct StarRatingView: View {
    let rating: Double
    var size: CGFloat = 14
    var fillColor: Color = ThemeManager.shared.statusWarning
    var emptyColor: Color = Color(.systemGray4)

    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<5) { index in
                Image(systemName: starName(for: index))
                    .font(.system(size: size, weight: .semibold))
                    .foregroundColor(index < Int(rating.rounded()) ? fillColor : emptyColor)
            }
        }
    }

    private func starName(for index: Int) -> String {
        let fullStars = Int(rating.rounded())
        if index < fullStars {
            return "star.fill"
        }
        return "star"
    }
}
