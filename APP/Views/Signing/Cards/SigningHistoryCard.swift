import SwiftUI

struct SigningHistoryCard: SwiftUI.View {
    @EnvironmentObject private var themeManager: ThemeManager
    let records: [SigningHistoryRecord]
    let accent: Color
    var onSelect: (SigningHistoryRecord) -> Void = { _ in }
    var onInstall: (SigningHistoryRecord) -> Void = { _ in }
    var onShare: (SigningHistoryRecord) -> Void = { _ in }
    var onDelete: (SigningHistoryRecord) -> Void = { _ in }
    var onToggleHidden: (SigningHistoryRecord) -> Void = { _ in }

    var body: some SwiftUI.View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: AppCorner.r(18), style: .continuous)
                    .fill(themeManager.surfacePrimary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppCorner.r(18), style: .continuous)
                    .strokeBorder(themeManager.subtleFill(0.06), lineWidth: 0.5)
            )
    }

    @ViewBuilder
    private var content: some SwiftUI.View {
        if records.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "clock")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(accent.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(accent.opacity(0.10))
                    )
                Text("sign_history_empty".localized)
                    .font(.app(size: 12, weight: .medium))
                    .foregroundStyle(themeManager.textPrimary)
                Spacer(minLength: 4)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(themeManager.subtleFill(0.03))
            )
        } else {
            VStack(spacing: 8) {
                ForEach(records) { record in
                    SigningHistoryRow(options: SigningHistoryRowOptions(
                        record: record,
                        isAvailable: true,
                        hasRetainedSource: false,
                        accentColor: accent,
                        isMultiSelecting: false,
                        isSelected: false,
                        onSelect: { onSelect(record) },
                        onToggleSelection: {},
                        onToggleHidden: { onToggleHidden(record) },
                        onDelete: { onDelete(record) },
                        onInstall: { onInstall(record) },
                        onShare: { onShare(record) }
                    ))
                }
            }
        }
    }
}
