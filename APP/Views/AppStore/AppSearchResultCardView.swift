import SwiftUI

struct AppSearchResultCardView: View {
    let app: iTunesSearchResult
    let onTap: () -> Void
    var onGetAction: (() -> Void)? = nil
    var isDownloading: Bool
    var showLicenseHint: Bool = false
    var isOwned: Bool? = nil
    var onHistory: (() -> Void)? = nil
    var actionTitle: String? = nil
    var iconURLOverride: String? = nil
    var previewFallbackIconURL: String? = nil
    var wholeCardTappable: Bool = true

    @Environment(ThemeManager.self) var themeManager
    @Environment(\.sizeCategory) private var sizeCategory

    private var ratingText: String {
        guard let rating = app.averageUserRating, rating > 0 else { return "" }
        return String(format: "%.1f", rating)
    }

    private var ratingCountText: String {
        guard let count = app.userRatingCount, count > 0 else { return "" }
        return formatRatingCount(count)
    }

    private var hasRating: Bool {
        guard let rating = app.averageUserRating, rating > 0,
              let count = app.userRatingCount, count > 0 else { return false }
        return true
    }

    @ViewBuilder
    var body: some View {
        let content = VStack(alignment: .leading, spacing: 16) {
            topSection
            screenshotsSection
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.clear)

        if wholeCardTappable {
            Button(action: onTap) { content }
                .buttonStyle(PlainButtonStyle())
                .id(app.trackId)
        } else {
            content
                .id(app.trackId)
        }
    }

    private var topSection: some View {
        HStack(alignment: .top, spacing: 12) {
            appIconView
            appInfoView
            getButtonView
        }
    }

    private var appIconView: some View {
        Group {
            if let iconURL = iconURLOverride ?? app.artworkUrl100, let url = URL(string: iconURL) {
                ResourceImage(
                    url: url,
                    pointSize: CGSize(width: 64, height: 64),
                    contentMode: .fill,
                    cornerRadius: AppCorner.r(14),
                    showsBorder: true
                )
                .frame(width: 64, height: 64)
            } else {
                // 占位：名称首字母，避免图标未到时出现空白或“消失”
                ZStack {
                    RoundedRectangle(cornerRadius: AppCorner.r(16), style: .continuous)
                        .fill(themeManager.accentColor.opacity(0.16))
                    Text(String(app.name.prefix(1)))
                        .font(.app(size: 26, weight: .semibold))
                        .foregroundColor(themeManager.accentForeground)
                }
                .frame(width: 64, height: 64)
            }
        }
        .liquidGlassSurface(
            cornerRadius: AppCorner.r(16),
            clear: true,
            live: true,
            interactive: false
        )
    }

    private var appInfoView: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let genre = app.primaryGenreName {
                Text(genre.uppercased())
                    .font(.app(size: 11, weight: .medium))
                    .foregroundColor(themeManager.textSecondary)
                    .lineLimit(1)
            } else {
                Text(" ")
                    .font(.app(size: 11, weight: .medium))
                    .foregroundColor(.clear)
            }

            Text(app.name)
                .font(.app(size: 17, weight: .semibold))
                .foregroundColor(themeManager.textPrimary)
                .lineLimit(1)

            if let developer = app.artistName {
                Text(developer)
                    .font(.app(size: 15))
                    .foregroundColor(themeManager.textSecondary)
                    .lineLimit(1)
            } else {
                Text(" ")
                    .font(.app(size: 15))
                    .foregroundColor(.clear)
            }

            if hasRating, let rating = app.averageUserRating {
                ratingView(rating: rating)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "star")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.clear)
                    Text("0.0")
                        .font(.app(size: 12))
                        .foregroundColor(.clear)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ratingView(rating: Double) -> some View {
        HStack(spacing: 4) {
            StarRatingView(rating: rating, size: 12)

            Text(ratingText)
                .font(.app(size: 12))
                .foregroundColor(themeManager.textSecondary)
                .lineLimit(1)
                .fixedSize()

            Text("·")
                .font(.app(size: 12))
                .foregroundColor(.secondary.opacity(0.6))
                .lineLimit(1)
                .fixedSize()

            Text(ratingCountText)
                .font(.app(size: 12))
                .foregroundColor(themeManager.textSecondary)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var getButtonView: some View {
        VStack(spacing: 2) {
            if onHistory != nil || onGetAction != nil {
                HStack(spacing: 6) {
                    if let onHistory {
                        Button(action: onHistory) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(themeManager.capsuleForeground)
                                .frame(width: 34, height: 32)
                                .liquidGlassActionCapsule()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("testflight_history_builds".localized)
                    }

                    if let onGetAction {
                        Group {
                            if isDownloading {
                                AppStoreProgressButtonStyle()
                            } else if isOwned == true {
                                Button(action: onGetAction) {
                                    AppStoreOwnedButtonStyle()
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button(action: onGetAction) {
                                    Text(buttonTitle)
                                }
                                .buttonStyle(AppStoreButtonStyle())
                            }
                        }
                    }
                }
            }
            if showLicenseHint, let owned = isOwned {
                licenseHintText(isOwned: owned)
            }
        }
    }

    private func licenseHintText(isOwned: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: isOwned ? "checkmark.circle.fill" : "arrow.down.circle")
                .font(.system(size: 10))
                .foregroundColor(isOwned ? .green : .secondary)
            Text(isOwned ? "status_owned".localized : "status_not_owned".localized)
                .font(.app(size: 10, weight: .medium))
                .foregroundColor(themeManager.textSecondary)
        }
    }

    @ViewBuilder
    private var screenshotsSection: some View {
        let screenshots = app.screenshotUrls ?? app.ipadScreenshotUrls ?? []
        if screenshots.isEmpty, let fallback = previewFallbackIconURL {
            fallbackPreview(fallback)
        } else if !screenshots.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(Array(screenshots.enumerated()), id: \.offset) { _, screenshotURL in
                        if let url = URL(string: screenshotURL) {
                            ArtworkView(
                                url: url,
                                pointSize: CGSize(width: screenshotWidth, height: screenshotHeight),
                                placeholderColor: .clear,
                                contentMode: .fit,
                                cornerRadius: 12,
                                showsBorder: true,
                                loadingAnimation: false
                            )
                            .frame(
                                width: screenshotWidth,
                                height: screenshotHeight
                            )
                            .clipped()
                        }
                    }
                }
                .padding(.horizontal, 0)
            }
        }
    }

    private func fallbackPreview(_ iconURL: String) -> some View {
        HStack(spacing: 12) {
            if let url = URL(string: iconURL) {
                ResourceImage(
                    url: url,
                    pointSize: CGSize(width: 56, height: 56),
                    contentMode: .fill,
                    cornerRadius: AppCorner.r(14),
                    showsBorder: true
                )
                .frame(width: 56, height: 56)
            } else {
                RoundedRectangle(cornerRadius: AppCorner.r(14), style: .continuous)
                    .fill(themeManager.accentColor.opacity(0.16))
                    .frame(width: 56, height: 56)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(app.trackName)
                    .font(.app(size: 13, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                    .lineLimit(1)
                Text("TestFlight Beta · 暂无商店预览")
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
            }

            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var screenshotWidth: CGFloat {
        140
    }

    private var screenshotHeight: CGFloat {
        250
    }

    private var buttonTitle: String {
        if let actionTitle { return actionTitle }
        if let fp = app.formattedPrice {
            let lower = fp.lowercased()
            if lower.contains("free") || fp == "free".localized || app.price == 0 {
                return "get".localized
            }
            return fp
        }
        return "get".localized
    }

    private func formatRatingCount(_ count: Int) -> String {
        CompactNumber.string(count)
    }
}


extension AppSearchResultCardView: Equatable {
    static func == (lhs: AppSearchResultCardView, rhs: AppSearchResultCardView) -> Bool {
        // app 必须整体比较：TF 帐户列表里 fallback→iTunes 元数据切换时 trackId 不变，
        // 只比 trackId 会让 SwiftUI 跳过重绘，预览图/开发者/评分等更新全部丢失。
        lhs.app == rhs.app
            && lhs.isDownloading == rhs.isDownloading
            && lhs.isOwned == rhs.isOwned
            && lhs.showLicenseHint == rhs.showLicenseHint
            && lhs.iconURLOverride == rhs.iconURLOverride
            && lhs.previewFallbackIconURL == rhs.previewFallbackIconURL
            && lhs.wholeCardTappable == rhs.wholeCardTappable
            && lhs.actionTitle == rhs.actionTitle
    }
}
