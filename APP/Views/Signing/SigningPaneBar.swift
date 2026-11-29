import SwiftUI
import UIKit

enum SigningPane: String, CaseIterable, Identifiable {
    case unsigned
    case signed
    case plugins

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unsigned: return "sign_pane_unsigned".localized
        case .signed: return "sign_pane_signed".localized
        case .plugins: return "sign_pane_plugins".localized
        }
    }

    var icon: String {
        switch self {
        case .unsigned: return "tray.and.arrow.down.fill"
        case .signed: return "checkmark.seal.fill"
        case .plugins: return "puzzlepiece.extension.fill"
        }
    }
}

struct SigningPaneBar: View {
    @Binding var selection: SigningPane
    var counts: [SigningPane: Int] = [:]
    var onSelect: ((SigningPane) -> Void)? = nil
    let accent: Color

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SigningPane.allCases) { pane in
                segment(pane)
            }
        }
        .padding(4)
        .liquidGlassSurface(cornerRadius: 24)
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(themeManager.hairline(colorScheme == .dark ? 0.16 : 0.08), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.10), radius: 14, y: 5)
    }

    private func segment(_ pane: SigningPane) -> some View {
        let isActive = selection == pane
        return Button {
            SoundEffects.play(.tick)
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                selection = pane
            }
            onSelect?(pane)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: pane.icon)
                    .font(.system(size: 10, weight: .bold))
                Text(pane.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let count = counts[pane], count > 0 {
                    Text("\(count)")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .opacity(0.72)
                }
            }
            .foregroundStyle(isActive ? selectedLabelColor : themeManager.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background {
                if isActive {
                    Capsule(style: .continuous)
                        .fill(accent)
                        .matchedGeometryEffect(id: "signing.pane.indicator", in: indicator)
                        .shadow(color: accent.opacity(0.35), radius: 6, y: 2)
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var selectedLabelColor: Color {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(accent).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return .white
        }
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return luminance > 0.62 ? Color.black.opacity(0.82) : Color.white
    }
}
