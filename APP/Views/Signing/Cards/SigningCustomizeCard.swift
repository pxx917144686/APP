import SwiftUI
import PhotosUI
import ImageIO

struct SigningCustomizeCard: SwiftUI.View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Binding var customization: SigningCustomization
    let accent: Color
    let colorScheme: ColorScheme
    let onPickIconFromFiles: () -> Void

    @State private var photoItem: PhotosPickerItem?
    @State private var iconPreview: UIImage?

    private let minimumOSOptions = ["12.0", "13.0", "14.0", "15.0", "16.0", "17.0", "18.0", "26.0", "27.0"]

    var body: some SwiftUI.View {
        SigningSectionCard(
            title: "sign_customize_section".localized,
            icon: "wand.and.stars",
            count: customization.enabledOptionCount,
            accent: accent
        ) {
            VStack(spacing: 10) {
                iconRow
                appearanceRow
                minimumOSRow

                Rectangle()
                    .fill(themeManager.subtleFill(0.06))
                    .frame(height: 0.5)

                toggleRow("sign_customize_file_sharing".localized, isOn: $customization.fileSharing)
                toggleRow("sign_customize_document_browser".localized, isOn: $customization.documentBrowser)
                toggleRow("sign_customize_promotion".localized, isOn: $customization.proMotion)
                toggleRow("sign_customize_game_mode".localized, isOn: $customization.gameMode)
                toggleRow("sign_customize_ipad_fullscreen".localized, isOn: $customization.ipadFullScreen)
                toggleRow("sign_customize_remove_url".localized, isOn: $customization.removeURLSchemes)
            }
        }
        .onAppear {
            iconPreview = Self.previewImage(from: customization.iconData)
        }
        .onChange(of: customization.iconData) { _, newValue in
            iconPreview = Self.previewImage(from: newValue)
        }
        .onChange(of: photoItem) { _, newValue in
            guard let newValue else { return }
            Task {
                let data = try? await newValue.loadTransferable(type: Data.self)
                await MainActor.run {
                    photoItem = nil
                    guard let data, Self.previewImage(from: data) != nil else {
                        AppPresenter.shared.present(alert: AppAlert(
                            title: "sign_error_title".localized,
                            message: "sign_customize_icon_failed".localized
                        ))
                        return
                    }
                    customization.iconData = data
                }
            }
        }
    }

    private var iconRow: some SwiftUI.View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(accent.opacity(0.10))
                    if let iconPreview {
                        Image(uiImage: iconPreview)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "app.badge")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(accent.opacity(0.85))
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("sign_customize_icon".localized)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(themeManager.textPrimary)
                    Text("sign_customize_icon_hint".localized)
                        .font(.system(size: 9))
                        .foregroundStyle(themeManager.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)
            }

            HStack(spacing: 6) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    chip(icon: "photo", title: "sign_customize_icon_photos".localized)
                }
                .buttonStyle(.plain)

                Button(action: onPickIconFromFiles) {
                    chip(icon: "folder", title: "sign_customize_icon_files".localized)
                }
                .buttonStyle(.plain)

                if customization.iconData != nil {
                    Button {
                        customization.iconData = nil
                        photoItem = nil
                    } label: {
                        chip(icon: "xmark", title: "sign_customize_icon_clear".localized)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private var appearanceRow: some SwiftUI.View {
        HStack(spacing: 8) {
            Text("sign_customize_appearance".localized)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textPrimary)
            Spacer(minLength: 6)
            Picker("", selection: $customization.appearance) {
                ForEach(SigningAppAppearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 196)
        }
    }

    private var minimumOSRow: some SwiftUI.View {
        HStack(spacing: 8) {
            Text("sign_customize_min_os".localized)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textPrimary)
            Spacer(minLength: 6)
            Picker("", selection: $customization.minimumOS) {
                Text("sign_customize_min_os_keep".localized).tag("")
                ForEach(minimumOSOptions, id: \.self) { version in
                    Text("iOS \(version)").tag(version)
                }
            }
            .pickerStyle(.menu)
            .tint(accent)
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some SwiftUI.View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textPrimary)
        }
        .tint(accent)
    }

    private func chip(icon: String, title: String) -> some SwiftUI.View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(title)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(accent)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(accent.opacity(0.10)))
    }

    private static func previewImage(from data: Data?) -> UIImage? {
        guard let data,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 132
              ] as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: image)
    }
}
