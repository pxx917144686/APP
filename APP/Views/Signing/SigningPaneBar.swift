import SwiftUI
import UIKit

enum SigningPane: String, CaseIterable, Identifiable {
    case unsigned
    case plugins
    case actions
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .unsigned: return "sign_pane_unsigned".localized
        case .plugins: return "sign_pane_plugins".localized
        case .actions: return "sign_pane_actions".localized
        case .history: return "sign_pane_history".localized
        }
    }

    var icon: String {
        switch self {
        case .unsigned: return "tray.and.arrow.down.fill"
        case .plugins: return "puzzlepiece.extension.fill"
        case .actions: return "signature"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

private struct GlassUnionModifier<ID: Hashable & Sendable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffectUnion(id: id, namespace: namespace)
        } else {
            content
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
    @Namespace private var glassUnion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SigningPane.allCases) { pane in
                segment(pane)
            }
        }
        .padding(4)
        .liquidGlassSurface(cornerRadius: 24, live: true, interactive: true)
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(themeManager.hairline(colorScheme == .dark ? 0.16 : 0.08), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.08), radius: 10, y: 4)
    }

    private func segment(_ pane: SigningPane) -> some View {
        let isActive = selection == pane
        return Button {
            SoundEffects.play(pane == .history ? .pop : .tick)
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                selection = pane
            }
            onSelect?(pane)
        } label: {
            VStack(alignment: .center, spacing: 2) {
                Image(systemName: pane.icon)
                    .font(.system(size: 12, weight: .bold))
                    .frame(height: 13)
                Text(pane.title)
                    .font(.app(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .multilineTextAlignment(.center)
                    .overlay(alignment: .trailing) {
                        if let count = counts[pane], count > 0 {
                            Text("\(count)")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .opacity(0.72)
                                .offset(x: 11)
                        }
                    }
            }
            .foregroundStyle(isActive ? selectedLabelColor : themeManager.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .center)
            .background {
                if isActive {
                    if #available(iOS 26.0, *) {
                        Capsule(style: .continuous)
                            .fill(accent.hdrAccent)
                            .matchedGeometryEffect(id: "signing.pane.indicator", in: indicator)
                            .shadow(color: accent.hdrGlow.opacity(0.35), radius: 6, y: 2)
                            .glassEffectTransition(.matchedGeometry)
                    } else {
                        Capsule(style: .continuous)
                            .fill(accent.hdrAccent)
                            .matchedGeometryEffect(id: "signing.pane.indicator", in: indicator)
                            .shadow(color: accent.hdrGlow.opacity(0.35), radius: 6, y: 2)
                    }
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(GlassUnionModifier(id: pane, namespace: glassUnion))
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
