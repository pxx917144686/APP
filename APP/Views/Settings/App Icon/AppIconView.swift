import SwiftUI
import UIKit

struct AltIcon: Identifiable {
	var displayName: String
	var author: String
	var key: String?
	var image: UIImage
	var id: String { key ?? displayName }

	init(displayName: String, author: String, key: String? = nil) {
		self.displayName = displayName
		self.author = author
		self.key = key
		self.image = AppIconView.loadIcon(key)
	}
}

extension Image {
    func appIconStyle(size: CGFloat = 64) -> some View {
        self
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
            .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)
    }
}

extension AppIconView {

	static func loadIcon(_ name: String?) -> UIImage {
		guard let iconName = name else {
			if let logo = UIImage(named: "AppLogo") {
				return logo
			}
			return UIImage(systemName: "app.fill") ?? UIImage()
		}

		if iconName == "app" {
			if let logo = UIImage(named: "AppLogo") {
				return logo
			}
		}

		if let image = UIImage(named: iconName) {
			return image
		}

		return UIImage(systemName: "app.fill") ?? UIImage()
	}

	static func getAllIconsFromFolder() -> [AltIcon] {
		let iconInfo: [(key: String?, displayNameKey: String, authorKey: String, suffix: String)] = [
			(nil, "icon_default", "icon_author", ""),
			("kana_love", "icon_love", "icon_author", ""),
			("kana_peek", "icon_peek", "icon_author", ""),
			("app_3d", "icon_default", "icon_author", " 3D"),
			("kana_love_3d", "icon_love", "icon_author", " 3D"),
			("kana_peek_3d", "icon_peek", "icon_author", " 3D")
		]

		return iconInfo.map { info in
			AltIcon(
				displayName: info.displayNameKey.localized + info.suffix,
				author: info.authorKey.localized,
				key: info.key
			)
		}
	}
}

struct AppIconView: View {
	@Binding var currentIcon: String?
	@EnvironmentObject private var themeManager: ThemeManager

	var allIcons: [AltIcon] {
		AppIconView.getAllIconsFromFolder()
	}

	var body: some View {
		ScrollView {
			VStack(spacing: 20) {

				LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
					ForEach(allIcons) { icon in
						_icon(icon: icon)
					}
				}
				.padding(.horizontal, 16)
			}
			.padding(.bottom, 30)
		}
		.navigationTitle("app_icon".localized)
		.onAppear {
			currentIcon = AppIconManager.shared.currentAlternateIconName
		}
	}
}

extension AppIconView {
	@ViewBuilder
	private func _icon(
		icon: AltIcon
	) -> some View {
		let isSelected: Bool = icon.key == nil ? currentIcon == nil : currentIcon == icon.key

		Button {
			if isSelected { return }

			AppIconManager.shared.setAlternateIconName(icon.key) { success, _ in
				DispatchQueue.main.async {
					if success {
						currentIcon = icon.key
						SoundEffects.play(.sparkle)
						UINotificationFeedbackGenerator().notificationOccurred(.success)
					} else {
						SoundEffects.play(.error)
						UINotificationFeedbackGenerator().notificationOccurred(.error)
					}
				}
			}
		} label: {
			ZStack(alignment: .bottomTrailing) {
				if icon.image.size.width > 0 && icon.image.size.height > 0 {
					Image(uiImage: icon.image)
						.appIconStyle()
						.overlay(
							RoundedRectangle(cornerRadius: 14.3, style: .continuous)
								.stroke(isSelected ? themeManager.accentColor : Color.clear, lineWidth: 2.5)
						)
				} else {
					RoundedRectangle(cornerRadius: 14.3, style: .continuous)
						.fill(themeManager.fillSecondary)
						.frame(width: 64, height: 64)
						.overlay(
							Image(systemName: "app.fill")
								.font(.system(size: 30))
								.foregroundColor(themeManager.textSecondary)
						)
				}

				if isSelected {
					Image(systemName: "checkmark.circle.fill")
						.font(.system(size: 20, weight: .bold))
						.symbolRenderingMode(.palette)
						.foregroundStyle(Color.white, themeManager.accentColor)
						.overlay(Circle().stroke(Color.white, lineWidth: 1.5))
						.offset(x: 4, y: 4)
				}
			}
			.padding(6)
		}
		.buttonStyle(.plain)
	}
}
