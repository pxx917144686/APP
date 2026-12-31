import SwiftUI
import UIKit

struct ConnectionLimitControl: View {
    @Binding var value: Int
    var accent: Color
    var totalBytes: Int64 = 0
    var showsHint: Bool = true
    @Environment(ThemeManager.self) private var themeManager

    private var current: Int {
        DownloadConnectionSettings.clamp(value)
    }

    private var hint: String {
        if totalBytes > 0 {
            let size = DownloadByteFormatter.file.string(fromByteCount: totalBytes)
            let effective = DownloadConnectionSettings.effectiveLimit(current, totalBytes: totalBytes)
            return "download_connections_effective".localized(size, effective)
        }
        return "download_connections_hint".localized
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(DownloadConnectionSettings.presets, id: \.self) { preset in
                    Button {
                        SoundEffects.play(.tick)
                        value = preset
                    } label: {
                        Text("\(preset)")
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundColor(current == preset ? themeManager.onAccent : themeManager.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .background {
                                if current == preset {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(accent)
                                } else {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.clear)
                                        .cachedGlassHighlight(cornerRadius: 8)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                                        )
                                }
                            }
                    }
                    .buttonStyle(SettingsRowPressStyle(cornerRadius: 8))
                    .animation(.easeInOut(duration: 0.09), value: current)
                    .accessibilityLabel("\(preset)")
                    .accessibilityAddTraits(current == preset ? .isSelected : [])
                }
            }

            if showsHint {
                Text(hint)
                    .font(.app(size: 11))
                    .foregroundStyle(themeManager.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
