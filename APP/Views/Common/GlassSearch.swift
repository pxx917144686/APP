import SwiftUI

struct GlassSearchItem: Identifiable, Sendable {
    let id: String
    let label: String
    var description: String? = nil
    var keywords: [String] = []

    init(value: String, label: String, description: String? = nil, keywords: [String] = []) {
        self.id = value
        self.label = label
        self.description = description
        self.keywords = keywords
    }
}

struct GlassSearchLayer: Identifiable {
    let value: String
    let label: String
    var icon: String = "magnifyingglass"
    var items: [GlassSearchItem] = []
    var search: ((String) async -> [GlassSearchItem])? = nil

    var id: String { value }
}

struct GlassSearch: View {
    let label: String
    var placeholder: String = ""
    let layers: [GlassSearchLayer]
    var limit: Int = 5
    var onAction: ((GlassSearchItem) -> Void)? = nil
    var onQueryChange: ((String) -> Void)? = nil

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var fieldFocused: Bool
    @State private var expanded = false
    @State private var query = ""
    @State private var activeLayer: String? = nil
    @State private var asyncResults: [String: [GlassSearchItem]] = [:]
    @State private var asyncPendingCount = 0
    @State private var itemsAppeared = false

    private var selectedLayer: GlassSearchLayer? {
        layers.first { $0.value == activeLayer }
    }

    private var showingChips: Bool {
        expanded && query.isEmpty
    }

    private var effectiveLayers: [GlassSearchLayer] {
        guard let activeLayer else { return layers }
        return layers.filter { $0.value == activeLayer }
    }

    private func matches(_ item: GlassSearchItem, query q: String) -> Bool {
        let haystack = [item.label, item.description ?? ""].joined(separator: " ").lowercased()
        return haystack.contains(q)
            || item.keywords.contains { $0.lowercased().contains(q) }
    }

    private var staticMatches: [GlassSearchItem] {
        let q = query.trimmedLowercased
        guard !q.isEmpty else { return [] }
        return effectiveLayers.flatMap { layer in
            layer.items.filter { matches($0, query: q) }
        }
    }

    private var asyncMatches: [GlassSearchItem] {
        let q = query.trimmedLowercased
        guard !q.isEmpty else { return [] }
        return effectiveLayers.flatMap { layer in
            (asyncResults[layer.value] ?? []).filter { matches($0, query: q) }
        }
    }

    private var results: [GlassSearchItem] {
        Array((staticMatches + asyncMatches).enumerated()
            .reduce(into: [GlassSearchItem]()) { acc, pair in
                if !acc.contains(where: { $0.id == pair.element.id }) {
                    acc.append(pair.element)
                }
            }
            .prefix(limit))
    }

    private var bestMatch: GlassSearchItem? {
        let q = query.trimmedLowercased
        guard !q.isEmpty else { return nil }
        let all = effectiveLayers.flatMap { layer in layer.items + (asyncResults[layer.value] ?? []) }
        return all.first { $0.label.lowercased().hasPrefix(q) }
            ?? all.first { $0.label.lowercased().contains(q) }
            ?? all.first { $0.keywords.contains { $0.lowercased().hasPrefix(q) } }
    }

    private var completionRemainder: String? {
        guard let match = bestMatch,
              match.label.lowercased().hasPrefix(query.trimmedLowercased),
              match.label.count > query.count else { return nil }
        return String(match.label.dropFirst(query.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.app(size: 12, weight: .medium))
                .foregroundStyle(themeManager.textSecondary)

            fieldPane

            if showingChips {
                chipsRow
                    .transition(
                        .scale(scale: 0.2, anchor: .trailing)
                        .combined(with: .opacity)
                    )
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: expanded)
        .onChange(of: query) { _, newValue in
            onQueryChange?(newValue)
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: query.isEmpty)
        .background {
            if expanded {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { collapse() }
            }
        }
        .task(id: taskKey) {
            await runAsyncSearches()
        }
    }


    private var fieldPane: some View {
        VStack(spacing: 0) {
            inputRow
                .padding(.horizontal, 14)
                .frame(minHeight: 44)

            if expanded, asyncPendingCount > 0, results.count < limit {
                pendingRow
            }

            if expanded, !results.isEmpty {
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 0.5)
                    .padding(.horizontal, 12)

                VStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                        resultRow(item)
                            .opacity(itemsAppeared ? 1 : 0)
                            .offset(y: itemsAppeared ? 0 : 8)
                            .blur(radius: itemsAppeared ? 0 : 2)
                            .animation(
                                reduceMotion
                                    ? nil
                                    : .easeOut(duration: 0.18).delay(Double(index) * 0.04),
                                value: itemsAppeared
                            )
                        if item.id != results.last?.id {
                            Rectangle()
                                .fill(Color.primary.opacity(0.06))
                                .frame(height: 0.5)
                                .padding(.leading, 40)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .background {
            GlassSurface(cornerRadius: expanded ? AppCorner.r(14) : 20, showsHighlight: true) {
                Color.clear
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: expanded ? AppCorner.r(14) : 20, style: .continuous))
        .onTapGesture {
            if !expanded { expand() }
        }
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(themeManager.textSecondary)

            ZStack(alignment: .leading) {
                TextField(placeholder, text: $query)
                    .font(.app(size: 15))
                    .foregroundStyle(themeManager.textPrimary)
                    .focused($fieldFocused)
                    .submitLabel(.done)
                    .onSubmit { adoptCompletion() }
                    .accessibilityLabel(label)
                if let remainder = completionRemainder {
                    HStack(spacing: 0) {
                        Text(query)
                            .font(.app(size: 15))
                            .opacity(0)
                        Text(remainder)
                            .font(.app(size: 15))
                            .foregroundStyle(themeManager.textSecondary.opacity(0.55))
                    }
                    .allowsHitTesting(false)
                }
            }

            if let layer = selectedLayer {
                HStack(spacing: 4) {
                    Image(systemName: layer.icon)
                        .font(.system(size: 10, weight: .semibold))
                    Text(layer.label)
                        .font(.app(size: 11, weight: .semibold))
                }
                .foregroundStyle(themeManager.accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(themeManager.accentColor.opacity(0.14)))

                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                        activeLayer = nil
                    }
                    Haptics.soft()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(themeManager.textSecondary)
                        .padding(6)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            } else if !query.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) {
                        query = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(themeManager.textSecondary.opacity(0.6))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var pendingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.mini)
            Text("正在搜索…")
                .font(.app(size: 12))
                .foregroundStyle(themeManager.textSecondary.opacity(0.7))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .transition(.opacity)
    }

    private func resultRow(_ item: GlassSearchItem) -> some View {
        let layer = layers.first { layer in
            layer.items.contains { $0.id == item.id } || (asyncResults[layer.value] ?? []).contains { $0.id == item.id }
        }
        return Button {
            Haptics.soft()
            SoundEffects.play(.tap)
            onAction?(item)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) {
                query = ""
                itemsAppeared = false
            }
        } label: {
            HStack(spacing: 10) {
                if let layer {
                    Image(systemName: layer.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                        .frame(width: 16)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.label)
                        .font(.app(size: 14, weight: .medium))
                        .foregroundStyle(themeManager.textPrimary)
                    if let description = item.description {
                        Text(description)
                            .font(.app(size: 11))
                            .foregroundStyle(themeManager.textSecondary.opacity(0.8))
                    }
                }
                Spacer(minLength: 8)
                if item.id == bestMatch?.id {
                    Text("回车补全")
                        .font(.app(size: 10, weight: .semibold))
                        .foregroundStyle(themeManager.accentColor.opacity(0.8))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }


    private var chipsRow: some View {
        HStack(spacing: 6) {
            ForEach(Array(effectiveLayers.enumerated()), id: \.element.id) { index, layer in
                chip(layer)
                    .opacity(itemsAppeared ? 1 : 0)
                    .scaleEffect(itemsAppeared ? 1 : 0.3, anchor: .trailing)
                    .animation(
                        reduceMotion
                            ? nil
                            : .spring(response: 0.3, dampingFraction: 0.68).delay(Double(index) * 0.05),
                        value: itemsAppeared
                    )
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    private func chip(_ layer: GlassSearchLayer) -> some View {
        Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                activeLayer = layer.value
            }
            Haptics.soft()
            SoundEffects.play(.tap)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: layer.icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(layer.label)
                    .font(.app(size: 12, weight: .semibold))
            }
            .foregroundStyle(themeManager.textPrimary.opacity(0.85))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Capsule().fill(themeManager.glassMaterial))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
            .contentShape(Capsule())
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 1.04))
    }


    private func expand() {
        guard !expanded else { return }
        expanded = true
        fieldFocused = true
        SoundEffects.play(.pop)
        guard !reduceMotion else {
            itemsAppeared = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            itemsAppeared = true
        }
    }

    private func collapse() {
        guard expanded else { return }
        SoundEffects.play(.dismiss)
        itemsAppeared = false
        neckDismissCleanup()
        expanded = false
        activeLayer = nil
        query = ""
        fieldFocused = false
    }

    private func neckDismissCleanup() {
        asyncResults = [:]
        asyncPendingCount = 0
    }

    private func adoptCompletion() {
        guard let match = bestMatch else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            query = match.label
            itemsAppeared = true
        }
        Haptics.soft()
    }

    private var taskKey: String {
        "\(expanded)|\(activeLayer ?? "all")|\(query)"
    }

    private func runAsyncSearches() async {
        guard expanded else { return }
        let q = query
        let asyncLayers = effectiveLayers.filter { $0.search != nil }
        asyncResults = asyncResults.filter { key, _ in
            effectiveLayers.contains { $0.value == key }
        }
        guard !asyncLayers.isEmpty, !q.isEmpty else {
            asyncPendingCount = 0
            return
        }
        asyncPendingCount = asyncLayers.count
        let searches = asyncLayers.map { ($0.value, $0.search!) }

        await withTaskGroup(of: (String, [GlassSearchItem]).self) { group in
            for (key, search) in searches {
                group.addTask {
                    (key, await search(q))
                }
            }
            for await (key, items) in group {
                guard !Task.isCancelled, q == query else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                    asyncResults[key] = items
                    asyncPendingCount = max(0, asyncPendingCount - 1)
                }
            }
        }
    }
}

private extension String {
    var trimmedLowercased: String {
        lowercased().trimmingCharacters(in: .whitespaces)
    }
}
