import SwiftUI

struct GlassDropdownAction: Identifiable {
    let id: String
    let label: String
    var icon: String? = nil
    var destructive: Bool = false
    var action: (() -> Void)? = nil

    init(id: String, label: String, icon: String? = nil, destructive: Bool = false, action: (() -> Void)? = nil) {
        self.id = id
        self.label = label
        self.icon = icon
        self.destructive = destructive
        self.action = action
    }
}

struct GlassDropdownMenu: View {
    let title: String
    let actions: [GlassDropdownAction]
    var over: Over = .center
    var menuWidth: CGFloat = 210
    /// 折叠态触发器宽度（nil = 与菜单同宽）。标题为空时触发器只显示箭头，
    /// 适合当作卡片角落的紧凑"▾"入口。
    var triggerWidth: CGFloat? = nil
    var triggerHeight: CGFloat = 48
    var onSelect: ((GlassDropdownAction) -> Void)? = nil

    enum Over { case center, leading, trailing }

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var itemsAppeared = false

    private let rowHeight: CGFloat = 42
    private var collapsedWidth: CGFloat { triggerWidth ?? menuWidth }
    private var collapsedHeight: CGFloat { triggerHeight }
    private var menuHeight: CGFloat { triggerHeight + CGFloat(actions.count) * rowHeight + 8 }
    private var cornerRadius: CGFloat { expanded ? 16 : collapsedHeight / 2 }

    private var firstDestructiveID: String? {
        actions.first { $0.destructive }?.id
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch over {
        case .leading: return .leading
        case .trailing: return .trailing
        case .center: return .center
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            triggerRow
                .frame(height: triggerHeight)
                .contentShape(Rectangle())
                .onTapGesture { toggle() }

            if expanded {
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 0.5)
                    .padding(.horizontal, 10)

                ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                    if action.destructive, action.id == firstDestructiveID {
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 0.5)
                            .padding(.horizontal, 10)
                    }
                    row(action)
                        .opacity(itemsAppeared ? 1 : 0)
                        .offset(y: itemsAppeared ? 0 : 8)
                        .blur(radius: itemsAppeared ? 0 : 2)
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.18).delay(Double(index) * 0.04),
                            value: itemsAppeared
                        )
                }
            }
        }
        .padding(.horizontal, title.isEmpty ? 8 : 16)
        .frame(width: expanded ? menuWidth : collapsedWidth)
        .frame(height: expanded ? menuHeight : collapsedHeight, alignment: .top)
        .background {
            GlassSurface(cornerRadius: cornerRadius, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: expanded)
        .background {
            if expanded {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { collapse() }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(expanded ? "已展开" : "已收起")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }

    private var triggerRow: some View {
        HStack(spacing: 8) {
            if !title.isEmpty {
                Text(title)
                    .font(.app(size: 15, weight: .semibold))
                    .foregroundStyle(themeManager.textPrimary)
                Spacer(minLength: 0)
            }
            Image(systemName: "chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(themeManager.textPrimary.opacity(0.6))
                .rotationEffect(.degrees(expanded ? 180 : 0))
        }
    }

    private func row(_ action: GlassDropdownAction) -> some View {
        Button {
            Haptics.soft()
            SoundEffects.play(.tap)
            onSelect?(action)
            action.action?()
            collapse()
        } label: {
            HStack(spacing: 10) {
                if let icon = action.icon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(action.destructive ? Color.red : themeManager.textSecondary)
                        .frame(width: 16)
                }
                Text(action.label)
                    .font(.app(size: 14))
                    .foregroundStyle(action.destructive ? Color.red : themeManager.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(action.label)
    }

    private func toggle() {
        expanded ? collapse() : expand()
    }

    private func expand() {
        guard !expanded else { return }
        SoundEffects.play(.pop)
        expanded = true
        guard !reduceMotion else {
            itemsAppeared = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            itemsAppeared = true
        }
    }

    private func collapse() {
        guard expanded else { return }
        SoundEffects.play(.dismiss)
        itemsAppeared = false
        expanded = false
    }
}

#Preview("GlassDropdownMenu") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager

        var body: some View {
            ZStack {
                LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                    .liquidLens(cornerRadius: 24, rim: 30, strength: 14)

                GlassDropdownMenu(
                    title: "Options",
                    actions: [
                        GlassDropdownAction(id: "rename", label: "Rename", icon: "pencil"),
                        GlassDropdownAction(id: "duplicate", label: "Duplicate", icon: "doc.on.doc"),
                        GlassDropdownAction(id: "share", label: "Share", icon: "square.and.arrow.up"),
                        GlassDropdownAction(id: "delete", label: "Delete", icon: "trash", destructive: true),
                    ],
                    over: .center
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
