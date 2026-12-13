import SwiftUI
import UIKit

struct ConnectionLimitControl: View {
    @Binding var value: Int
    var accent: Color
    var totalBytes: Int64 = 0
    var showsHint: Bool = true
    @EnvironmentObject private var themeManager: ThemeManager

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
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        SoundEffects.play(.tick)
                        value = preset
                    } label: {
                        Text("\(preset)")
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundColor(current == preset ? .white : .primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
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
                    .buttonStyle(PlainButtonStyle())
                    .animation(.easeInOut(duration: 0.15), value: current)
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
