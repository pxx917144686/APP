import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Destinations

enum QuickLaunchDestination: String, AppEnum {
    case downloads
    case sign
    case decrypt
    case search
    case testflight
    case settings

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "widget_quick_launch_name")
    }

    static var caseDisplayRepresentations: [QuickLaunchDestination: DisplayRepresentation] {
        [
            .downloads: .init(title: "tab_downloads", image: .init(systemName: "arrow.down.circle.fill")),
            .sign: .init(title: "tab_sign", image: .init(systemName: "signature")),
            .decrypt: .init(title: "tab_decrypt", image: .init(systemName: "lock.open")),
            .search: .init(title: "tab_search", image: .init(systemName: "magnifyingglass.circle.fill")),
            .testflight: .init(title: "tab_testflight", image: .init(systemName: "paperplane.fill")),
            .settings: .init(title: "tab_settings", image: .init(systemName: "gearshape.fill"))
        ]
    }

    static let fallback: [QuickLaunchDestination] = [.downloads, .sign, .decrypt, .search]

    var titleKey: LocalizedStringKey {
        switch self {
        case .downloads: return "tab_downloads"
        case .sign: return "tab_sign"
        case .decrypt: return "tab_decrypt"
        case .search: return "tab_search"
        case .testflight: return "tab_testflight"
        case .settings: return "tab_settings"
        }
    }

    var symbol: String {
        switch self {
        case .downloads: return "arrow.down.circle.fill"
        case .sign: return "signature"
        case .decrypt: return "lock.open"
        case .search: return "magnifyingglass.circle.fill"
        case .testflight: return "paperplane.fill"
        case .settings: return "gearshape.fill"
        }
    }

    var tint: Color {
        switch self {
        case .downloads: return .blue
        case .sign: return .purple
        case .decrypt: return .teal
        case .search: return .orange
        case .testflight: return .indigo
        case .settings: return .gray
        }
    }

    var url: URL? {
        URL(string: "bambooapp://tab?name=\(rawValue)")
    }
}

// MARK: - Configuration Intent

struct ConfigureQuickLaunchIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "widget_quick_launch_name"
    static var description = IntentDescription("widget_quick_launch_desc")

    @Parameter(title: "1", default: .downloads) var slot1: QuickLaunchDestination?
    @Parameter(title: "2", default: .sign) var slot2: QuickLaunchDestination?
    @Parameter(title: "3", default: .decrypt) var slot3: QuickLaunchDestination?
    @Parameter(title: "4", default: .search) var slot4: QuickLaunchDestination?
    @Parameter(title: "5", default: .testflight) var slot5: QuickLaunchDestination?
    @Parameter(title: "6", default: .settings) var slot6: QuickLaunchDestination?

    var destinations: [QuickLaunchDestination] {
        let picked = [slot1, slot2, slot3, slot4, slot5, slot6].compactMap(\.self)
        var seen = Set<QuickLaunchDestination>()
        let unique = picked.filter { seen.insert($0).inserted }
        return unique.isEmpty ? QuickLaunchDestination.fallback : unique
    }
}

// MARK: - Timeline

struct QuickLaunchEntry: TimelineEntry {
    let date: Date
    let destinations: [QuickLaunchDestination]
}

private struct QuickLaunchProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuickLaunchEntry {
        QuickLaunchEntry(date: .now, destinations: QuickLaunchDestination.fallback)
    }

    func snapshot(for configuration: ConfigureQuickLaunchIntent, in context: Context) async -> QuickLaunchEntry {
        QuickLaunchEntry(date: .now, destinations: configuration.destinations)
    }

    func timeline(for configuration: ConfigureQuickLaunchIntent, in context: Context) async -> Timeline<QuickLaunchEntry> {
        Timeline(entries: [QuickLaunchEntry(date: .now, destinations: configuration.destinations)], policy: .never)
    }
}

// MARK: - Widget

struct QuickLaunchWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "QuickLaunchWidget", intent: ConfigureQuickLaunchIntent.self, provider: QuickLaunchProvider()) { entry in
            QuickLaunchGridView(destinations: entry.destinations)
                .modifier(WidgetSurface())
        }
        .configurationDisplayName("widget_quick_launch_name")
        .description("widget_quick_launch_desc")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Views

private struct QuickLaunchGridView: View {
    @Environment(\.widgetFamily) private var family
    let destinations: [QuickLaunchDestination]

    private var columns: Int {
        family == .systemSmall ? 2 : 3
    }

    private var visible: [QuickLaunchDestination] {
        Array(destinations.prefix(family == .systemSmall ? 4 : 6))
    }

    private var metrics: (icon: CGFloat, label: CGFloat, tileRadius: CGFloat, gap: CGFloat, padding: CGFloat) {
        switch family {
        case .systemLarge: return (icon: 30, label: 13, tileRadius: 18, gap: 12, padding: 16)
        case .systemMedium: return (icon: 22, label: 11, tileRadius: 14, gap: 10, padding: 12)
        default: return (icon: 20, label: 11, tileRadius: 14, gap: 8, padding: 12)
        }
    }

    var body: some View {
        let m = metrics
        VStack(spacing: m.gap) {
            ForEach(gridRows(visible, columns: columns).indices, id: \.self) { rowIndex in
                HStack(spacing: m.gap) {
                    ForEach(gridRows(visible, columns: columns)[rowIndex], id: \.rawValue) { destination in
                        tile(destination, metrics: m)
                    }
                }
            }
        }
        .padding(m.padding)
    }

    private func gridRows(_ items: [QuickLaunchDestination], columns: Int) -> [[QuickLaunchDestination]] {
        var rows: [[QuickLaunchDestination]] = []
        var current: [QuickLaunchDestination] = []
        for item in items {
            current.append(item)
            if current.count == columns {
                rows.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            rows.append(current)
        }
        return rows
    }

    private func tile(_ destination: QuickLaunchDestination, metrics m: (icon: CGFloat, label: CGFloat, tileRadius: CGFloat, gap: CGFloat, padding: CGFloat)) -> some View {
        Group {
            if let url = destination.url {
                Link(destination: url) { tileContent(destination, metrics: m) }
            } else {
                tileContent(destination, metrics: m)
            }
        }
        .accessibilityLabel(Text(destination.titleKey))
    }

    private func tileContent(_ destination: QuickLaunchDestination, metrics m: (icon: CGFloat, label: CGFloat, tileRadius: CGFloat, gap: CGFloat, padding: CGFloat)) -> some View {
        VStack(spacing: m.gap / 2) {
            Image(systemName: destination.symbol)
                .font(.system(size: m.icon, weight: .semibold))
                .foregroundStyle(destination.tint)
            Text(destination.titleKey)
                .font(.system(size: m.label, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: m.tileRadius, style: .continuous))
    }
}
