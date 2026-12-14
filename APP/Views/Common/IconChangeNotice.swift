import SwiftUI
import UIKit

struct IconChangeNotice: Identifiable, Equatable {
    let id = UUID()
    var iconName: String?
    var message: String

    static func == (lhs: IconChangeNotice, rhs: IconChangeNotice) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
final class IconChangeNoticePresenter: ObservableObject {
    static let shared = IconChangeNoticePresenter()

    @Published private(set) var notice: IconChangeNotice?

    private var dismissTask: Task<Void, Never>?

    func show(iconName: String?, message: String, duration: TimeInterval = 2.4) {
        dismissTask?.cancel()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
            notice = IconChangeNotice(iconName: iconName, message: message)
        }
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(duration, 0.8) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        withAnimation(.easeOut(duration: 0.22)) {
            notice = nil
        }
    }
}

struct IconChangeNoticeCard: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let notice: IconChangeNotice

    private var iconImage: UIImage {
        AppIconView.loadIcon(notice.iconName)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(uiImage: iconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                )

            Text(notice.message)
                .font(.app(size: 14, weight: .semibold))
                .foregroundStyle(themeManager.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 44, alignment: .center)

            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    themeManager.liquidGlassEnabled
                        ? AnyShapeStyle(themeManager.glassMaterial)
                        : AnyShapeStyle(themeManager.surfacePrimary)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 16, x: 0, y: 8)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct IconChangeNoticeHost: ViewModifier {
    @ObservedObject private var presenter = IconChangeNoticePresenter.shared

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let notice = presenter.notice {
                    IconChangeNoticeCard(notice: notice)
                        .padding(.horizontal, 18)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .onTapGesture { presenter.dismiss() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .appIconDidChange)) { note in
                let name = note.userInfo?["iconName"] as? String
                presenter.show(
                    iconName: (name?.isEmpty ?? true) ? nil : name,
                    message: "icon_set_success".localized
                )
            }
    }
}

extension View {
    func iconChangeNoticeHost() -> some View {
        modifier(IconChangeNoticeHost())
    }
}
