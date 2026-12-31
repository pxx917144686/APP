import ActivityKit
import SwiftUI
import WidgetKit

@available(iOSApplicationExtension 16.1, *)
struct APPWidgetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: IslandAttributes.self) { context in
            Group {
                if context.attributes.kind == IslandTaskKind.app {
                    AppPresenceLockCard(state: context.state)
                        .widgetURL(URL(string: "appisland://app"))
                } else if context.attributes.kind == "sign" {
                    LockScreenCard(state: context.state, kind: context.attributes.kind)
                } else {
                    PlayerCard(
                        state: context.state,
                        startedAt: context.attributes.startedAt,
                        taskKey: context.attributes.taskKey,
                        kind: context.attributes.kind
                    )
                }
            }
            .activityBackgroundTint(Color.black.opacity(0.82))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let kind = context.attributes.kind
            let taskKey = context.attributes.taskKey
            let keyEncoded = taskKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let isPlayer = kind != "sign"

            if kind == IslandTaskKind.app {
                return DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) {
                        HStack(spacing: 9) {
                            AppGlyph(size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.title)
                                    .font(.headline)
                                    .lineLimit(1)
                                Text(state.phase)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    DynamicIslandExpandedRegion(.trailing) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 4)
                    }
                    DynamicIslandExpandedRegion(.bottom) {
                        Text(state.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } compactLeading: {
                    AppGlyph(size: 18)
                } compactTrailing: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                } minimal: {
                    AppGlyph(size: 20)
                }
                .widgetURL(URL(string: "appisland://app"))
                .keylineTint(.blue)
            }

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        if isPlayer {
                            Artwork(size: 34, paused: state.status == "paused", iconFile: state.iconFile)
                        } else {
                            KindBadge(kind: kind, status: state.status)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.title)
                                .font(.headline)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                StatusIcon(status: state.status)
                                Text(state.detail.isEmpty ? state.phase : state.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        if state.status == "done" {
                            TelegramCheckmark(size: 18, color: tint(for: state.status, kind: kind))
                        } else {
                            Text(progressLabel(for: state))
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                                .numericProgressTransition(state.progress)
                                .foregroundStyle(tint(for: state.status, kind: kind))
                        }
                        if !state.remaining.isEmpty {
                            Text(state.remaining)
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.center) {
                    if isPlayer {
                        PlayerProgress(state: state, startedAt: context.attributes.startedAt)
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        systemProgressBar(state: state, tint: tint(for: state.status, kind: kind))

                        if kind == "sign", state.status == "running" {
                                HStack(spacing: 10) {
                                    Link(destination: URL(string: "appisland://tab?name=sign")!) {
                                        Image(systemName: "arrow.up.right.square")
                                            .font(.system(size: 14, weight: .semibold))
                                            .frame(maxWidth: .infinity, minHeight: 28)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(tint(for: state.status, kind: kind))

                                    Link(destination: URL(string: "appisland://cancel?key=\(keyEncoded)")!) {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 14, weight: .semibold))
                                            .frame(maxWidth: .infinity, minHeight: 28)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }

            } compactLeading: {
                if isPlayer {
                    Artwork(size: 18, paused: state.status == "paused", iconFile: state.iconFile)
                } else {
                    HStack(spacing: 4) {
                        KindBadge(kind: kind, status: state.status)
                        Image(systemName: kindSymbol(kind))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            } compactTrailing: {
                if state.status == "done" {
                    TelegramCheckmark(size: 12, color: tint(for: state.status, kind: kind))
                } else {
                    Text(progressLabel(for: state))
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .numericProgressTransition(state.progress)
                        .foregroundStyle(tint(for: state.status, kind: kind))
                }
            } minimal: {
                ZStack {
                    ProgressRing(value: state.progress, color: tint(for: state.status, kind: kind))
                    if state.status == "done" {
                        TelegramCheckmark(
                            size: 10,
                            color: tint(for: state.status, kind: kind),
                            lineWidth: 1.5
                        )
                    } else {
                        Image(systemName: kindSymbol(kind))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(tint(for: state.status, kind: kind))
                    }
                }
            }
            .widgetURL(URL(string: "appisland://detail?key=\(keyEncoded)"))
            .keylineTint(tint(for: state.status, kind: kind))
        }
    }

    @ViewBuilder
    private func systemProgressBar(state: IslandAttributes.ContentState, tint: Color) -> some SwiftUI.View {
        if let start = state.progressBarStart, let end = state.progressBarEnd,
           end > start, state.status == "running" {
            ProgressView(timerInterval: start...end, countsDown: false)
                .progressViewStyle(.linear)
                .tint(tint)
                .frame(maxWidth: .infinity)
        } else {
            ProgressView(value: state.progress)
                .progressViewStyle(.linear)
                .tint(tint)
                .frame(maxWidth: .infinity)
        }
    }

    private func tint(for status: String, kind: String) -> Color {
        switch status {
        case "done": return .green
        case "failed": return .red
        case "cancelled": return .gray
        case "paused": return .orange
        default: return kind == "sign" ? .purple : .blue
        }
    }

    private func kindSymbol(_ kind: String) -> String {
        kind == "sign" ? "signature" : "arrow.down.to.line"
    }
}

private func progressLabel(for state: IslandAttributes.ContentState) -> String {
    switch state.status {
    case "done": return "✓"
    case "failed": return "!"
    case "cancelled": return "×"
    default:
        // ContentState crosses a process boundary; Int(NaN * 100) would trap the extension.
        guard state.progress.isFinite, state.progress > 0 else { return "…" }
        return "\(Int(min(state.progress, 1) * 100))%"
    }
}

private struct AppGlyph: View {
    var size: CGFloat

    var body: some View {
        Image("AppIconBadge")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

private struct AppPresenceLockCard: View {
    let state: IslandAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            AppGlyph(size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(state.phase)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .padding(14)
    }
}

private struct Artwork: View {
    var size: CGFloat
    var paused: Bool
    var iconFile: String? = nil

    private var icon: UIImage? {
        Self.loadIcon(named: iconFile)
    }

    static func loadIcon(named file: String?) -> UIImage? {
        guard let file, !file.isEmpty,
              let root = FileManager.default.containerURL(
                  forSecurityApplicationGroupIdentifier: AppGroupResolver.identifier
              ) else { return nil }
        return UIImage(contentsOfFile: root.appendingPathComponent("island-icons/\(file)").path)
    }

    var body: some View {
        Group {
            if let icon {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFill()
            } else {
                Image("AppIconBadge")
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if paused, size >= 24 {
                Image(systemName: "pause.fill")
                    .font(.system(size: size * 0.24, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(size * 0.08)
                    .background(Circle().fill(Color.orange))
                    .offset(x: size * 0.08, y: size * 0.08)
            }
        }
    }
}

private struct PlayerProgress: View {
    let state: IslandAttributes.ContentState
    let startedAt: Date

    var body: some View {
        HStack {
            Text(startedAt, style: .timer)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
            Text(state.remaining.isEmpty ? state.phase : state.remaining)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PlayerCard: View {
    let state: IslandAttributes.ContentState
    let startedAt: Date
    let taskKey: String
    let kind: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Artwork(size: 52, paused: state.status == "paused", iconFile: state.iconFile)
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(state.detail.isEmpty ? state.phase : state.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if state.status == "done" {
                    TelegramCheckmark(size: 20, color: .green)
                } else {
                    Text(progressLabel(for: state))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .numericProgressTransition(state.progress)
                        .foregroundStyle(state.status == "paused" ? .orange : .blue)
                }
            }
            if let start = state.progressBarStart, let end = state.progressBarEnd,
               end > start, state.status == "running" {
                ProgressView(timerInterval: start...end, countsDown: false)
                    .progressViewStyle(.linear)
                    .tint(state.status == "paused" ? .orange : .blue)
            } else {
                IslandProgressBar(
                    progress: state.progress,
                    tint: state.status == "paused" ? .orange : .blue,
                    height: 8,
                    track: .white.opacity(0.22)
                )
            }
            HStack {
                Text(startedAt, style: .timer)
                    .monospacedDigit()
                Spacer()
                Text(state.remaining.isEmpty ? state.phase : state.remaining)
                    .monospacedDigit()
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(14)
    }
}

private struct StatusIcon: View {
    let status: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
    }

    private var symbol: String {
        switch status {
        case "done": return "checkmark.circle.fill"
        case "failed": return "exclamationmark.circle.fill"
        case "cancelled": return "xmark.circle.fill"
        case "paused": return "pause.circle.fill"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    private var color: Color {
        switch status {
        case "done": return .green
        case "failed": return .red
        case "cancelled": return .gray
        case "paused": return .orange
        default: return .blue
        }
    }
}

private struct KindBadge: View {
    let kind: String
    let status: String

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.22))
                .frame(width: 20, height: 20)
            Image(systemName: kind == "sign" ? "signature" : "arrow.down.to.line")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
        }
    }

    private var tint: Color {
        switch status {
        case "done": return .green
        case "failed": return .red
        case "paused": return .orange
        default: return kind == "sign" ? .purple : .blue
        }
    }
}

private struct ProgressRing: View {
    let value: Double
    let color: Color

    private let lineWidth: CGFloat = 2

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.02, min(value, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 24, height: 24)
        .animation(.linear(duration: 0.2), value: value)
    }
}

private struct LockScreenCard: View {
    let state: IslandAttributes.ContentState
    let kind: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                KindBadge(kind: kind, status: state.status)
                Text(state.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if state.status == "done" {
                    TelegramCheckmark(size: 20, color: .green)
                } else {
                    Text(progressLabel(for: state))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .numericProgressTransition(state.progress)
                }
            }
            IslandProgressBar(progress: state.progress, tint: tint, height: 8, track: .white.opacity(0.22))
            HStack(spacing: 4) {
                StatusIcon(status: state.status)
                Text(state.detail)
                Spacer()
                if !state.remaining.isEmpty {
                    Text(state.remaining)
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(14)
    }

    private var tint: Color {
        switch state.status {
        case "done": return .green
        case "failed": return .red
        case "cancelled": return .gray
        case "paused": return .orange
        default: return kind == "sign" ? .purple : .blue
        }
    }
}

extension View {
    @ViewBuilder
    func numericProgressTransition(_ value: Double) -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.numericText(value: value))
        } else {
            self.contentTransition(.numericText())
        }
    }
}
