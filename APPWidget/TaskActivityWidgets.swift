import ActivityKit
import SwiftUI
import WidgetKit

@available(iOSApplicationExtension 16.1, *)
private func staleTaskIsland(title: String, phase: String, symbol: String, tab: String) -> DynamicIsland {
    DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
            HStack(spacing: 8) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(phase)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        DynamicIslandExpandedRegion(.trailing) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        DynamicIslandExpandedRegion(.bottom) {
            Text("widget_activity_stale")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    } compactLeading: {
        Image(systemName: "clock.badge.exclamationmark")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
    } compactTrailing: {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    } minimal: {
        Image(systemName: "clock.badge.exclamationmark")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
    }
    .widgetURL(URL(string: "appisland://tab?name=\(tab)"))
    .keylineTint(.gray)
}

@available(iOSApplicationExtension 16.1, *)
private func activityIsStale<Attributes: ActivityAttributes>(_ context: ActivityViewContext<Attributes>) -> Bool {
    if #available(iOSApplicationExtension 16.2, *) {
        return context.isStale
    }
    return false
}

private struct TaskStaleCard: View {
    let title: String
    let caption: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .privacySensitive()
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }
}

@available(iOSApplicationExtension 16.1, *)
struct DecryptActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DecryptActivityAttributes.self) { context in
            Group {
                if activityIsStale(context) {
                    TaskStaleCard(title: context.state.title, caption: context.state.step)
                } else {
                    DecryptLockCard(state: context.state)
                }
            }
            .activityBackgroundTint(Color.black.opacity(0.82))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let keyEncoded = context.attributes.taskKey
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

            if activityIsStale(context) {
                return staleTaskIsland(title: state.title, phase: state.step, symbol: "lock.open", tab: "decrypt")
            }

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        DecryptBadge(status: state.status)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.title)
                                .font(.headline)
                                .lineLimit(1)
                            Text(state.step)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(state.status == "done" ? "✓" : "\(state.entryCount)")
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(decryptTint(status: state.status))
                        if state.status != "done" {
                            Text("widget_entries_unit")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        Link(destination: URL(string: "appisland://tab?name=decrypt")!) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(decryptTint(status: state.status))
                        .accessibilityLabel(Text("widget_open"))

                        if state.status == "running" {
                            Link(destination: URL(string: "appisland://cancel?key=\(keyEncoded)")!) {
                                Image(systemName: "xmark.circle")
                                    .font(.system(size: 15, weight: .semibold))
                                    .frame(maxWidth: .infinity, minHeight: 30)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(Text("widget_cancel"))
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "lock.open.laptopcomputer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(decryptTint(status: state.status))
            } compactTrailing: {
                Text(state.status == "done" ? "✓" : "\(state.entryCount)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(decryptTint(status: state.status))
            } minimal: {
                Image(systemName: state.status == "done" ? "checkmark" : "lock.open")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(decryptTint(status: state.status))
            }
            .widgetURL(URL(string: "appisland://tab?name=decrypt"))
            .keylineTint(decryptTint(status: state.status))
        }
    }
}

@available(iOSApplicationExtension 16.1, *)
struct InstallActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: InstallActivityAttributes.self) { context in
            Group {
                if activityIsStale(context) {
                    TaskStaleCard(title: context.state.title, caption: context.state.step)
                } else {
                    InstallLockCard(state: context.state)
                }
            }
            .activityBackgroundTint(Color.black.opacity(0.82))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state

            if activityIsStale(context) {
                return staleTaskIsland(title: state.title, phase: state.step, symbol: "shippingbox.fill", tab: "downloads")
            }

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        InstallBadge(status: state.status)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.title)
                                .font(.headline)
                                .lineLimit(1)
                            Text(state.step)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: installSymbol(status: state.status))
                        .font(.title3)
                        .foregroundStyle(installTint(status: state.status))
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        Link(destination: URL(string: "appisland://tab?name=downloads")!) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(installTint(status: state.status))
                        .accessibilityLabel(Text("widget_open"))
                    }
                }
            } compactLeading: {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(installTint(status: state.status))
            } compactTrailing: {
                Image(systemName: installSymbol(status: state.status))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(installTint(status: state.status))
            } minimal: {
                Image(systemName: installSymbol(status: state.status))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(installTint(status: state.status))
            }
            .widgetURL(URL(string: "appisland://tab?name=downloads"))
            .keylineTint(installTint(status: state.status))
        }
    }
}

private struct DecryptBadge: View {
    let status: String

    var body: some View {
        ZStack {
            Circle()
                .fill(decryptTint(status: status).opacity(0.22))
                .frame(width: 20, height: 20)
            Image(systemName: "lock.open.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(decryptTint(status: status))
        }
    }
}

private struct InstallBadge: View {
    let status: String

    var body: some View {
        ZStack {
            Circle()
                .fill(installTint(status: status).opacity(0.22))
                .frame(width: 20, height: 20)
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(installTint(status: status))
        }
    }
}

private struct DecryptLockCard: View {
    let state: DecryptActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                DecryptBadge(status: state.status)
                Text(state.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(state.status == "done" ? "✓" : "\(state.entryCount)")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }
            if state.status == "running" {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(decryptTint(status: state.status))
            } else {
                HStack(spacing: 6) {
                    Image(systemName: decryptSymbol(status: state.status))
                    Text("\(state.entryCount)")
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(decryptTint(status: state.status))
            }
            HStack(spacing: 4) {
                Image(systemName: "gearshape.2")
                    .font(.caption2)
                Text(state.step)
                Spacer()
                if !state.detail.isEmpty {
                    Text(state.detail)
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
    }
}

private struct InstallLockCard: View {
    let state: InstallActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                InstallBadge(status: state.status)
                Text(state.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Image(systemName: installSymbol(status: state.status))
                    .font(.title3)
                    .foregroundStyle(installTint(status: state.status))
            }
            HStack(spacing: 4) {
                Text(state.step)
                Spacer()
                if !state.detail.isEmpty {
                    Text(state.detail)
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
    }
}

private func decryptSymbol(status: String) -> String {
    switch status {
    case "done": return "checkmark.circle.fill"
    case "failed": return "exclamationmark.circle.fill"
    case "cancelled": return "xmark.circle.fill"
    default: return "gearshape.2"
    }
}

private func decryptTint(status: String) -> Color {
    switch status {
    case "done": return .green
    case "failed": return .red
    case "cancelled": return .gray
    default: return .teal
    }
}

private func installTint(status: String) -> Color {
    switch status {
    case "done": return .green
    case "failed": return .red
    default: return .indigo
    }
}

private func installSymbol(status: String) -> String {
    switch status {
    case "done": return "checkmark.circle.fill"
    case "failed": return "exclamationmark.circle.fill"
    default: return "arrow.up.forward.app"
    }
}
