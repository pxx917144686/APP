import SwiftUI
import UIKit

struct SigningResultCard: SwiftUI.View {
    let output: URL
    let onShare: () -> Void
    let onInstall: () -> Void
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var icon: UIImage?

    private var info: SigningIPAInfo? {
        try? SigningIPAInfo.read(url: output)
    }

    private var isSelf: Bool {
        info?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    var body: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let icon {
                            Image(uiImage: icon)
                                .resizable()
                                .scaledToFill()
                        } else {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(themeManager.fillTertiary)
                                .overlay(
                                    Image(systemName: "app.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(themeManager.textSecondary)
                                )
                        }
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .liquidGlassSurface(cornerRadius: 9, clear: true, live: true, interactive: false)

                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.green)
                        .background(Circle().fill(themeManager.surfacePrimary))
                        .offset(x: 3, y: 3)
                }
                Text("sign_result_title".localized)
                    .font(.app(size: 13, weight: .bold))
                Spacer()
                Text(info?.sizeText ?? "")
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
            }

            if let info {
                HStack(spacing: 6) {
                    chip("sign_result_bundle_id".localized, info.bundleIdentifier, color: isSelf ? .red : .secondary)
                    chip("sign_version".localized, info.version, color: .secondary)
                }
            }

            if isSelf {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.red)
                    Text("sign_result_same_warning".localized)
                        .font(.app(size: 9.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button(action: onShare) {
                    Label("sign_share".localized, systemImage: "square.and.arrow.up")
                        .font(.app(size: 10, weight: .semibold))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .liquidGlassActionCapsule()
                }
                .buttonStyle(.plain)

                Button(action: onInstall) {
                    Label("sign_install".localized, systemImage: "arrow.down.app.fill")
                        .font(.app(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .liquidGlassActionCapsule(tint: .cyan.opacity(0.7))
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: AppCorner.r(18), style: .continuous)
                .fill(themeManager.surfacePrimary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppCorner.r(18), style: .continuous)
                .strokeBorder(isSelf ? Color.red.opacity(0.25) : themeManager.subtleFill(0.06), lineWidth: 0.5)
        )
        .revealOnAppear()
        .onAppear(perform: loadIcon)
        .onChange(of: output) { _, _ in loadIcon() }
    }

    private func loadIcon() {
        if let cached = SigningHistoryIconStore.shared.cachedImage(for: output) {
            icon = cached
            return
        }
        SigningHistoryIconStore.shared.image(for: output) { image in
            icon = image
        }
    }

    private func chip(_ title: String, _ value: String, color: Color) -> some SwiftUI.View {
        HStack(spacing: 3) {
            Text(title)
                .font(.app(size: 7.5))
                .foregroundStyle(themeManager.textSecondary)
            Text(value)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(themeManager.subtleFill(0.04)))
    }
}
