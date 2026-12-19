import SwiftUI

struct GlassMenuAction: Identifiable {
    let id: String
    let label: String
    var icon: String? = nil
    var destructive: Bool = false
    var action: (() -> Void)? = nil
    var children: [GlassMenuAction]? = nil

    init(id: String, label: String, icon: String? = nil, destructive: Bool = false, action: (() -> Void)? = nil, children: [GlassMenuAction]? = nil) {
        self.id = id
        self.label = label
        self.icon = icon
        self.destructive = destructive
        self.action = action
        self.children = children
    }
}

struct GlassMenu: View {
    let actions: [GlassMenuAction]
    var triggerIcon: String = "ellipsis"
    var onSelect: ((GlassMenuAction) -> Void)? = nil

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var neckVisible = false
    @State private var itemsAppeared = false
    @State private var submenu: (title: String, items: [GlassMenuAction])? = nil

    var body: some View {
        VStack(spacing: 0) {
            trigger

            if expanded {
                neck
                menu
                    .transition(
                        .scale(scale: 0.62, anchor: .top)
                        .combined(with: .opacity)
                    )
                    .zIndex(1)
            }
        }
        .background {
            if expanded {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { collapse() }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.76), value: expanded)
    }

    private var trigger: some View {
        Button {
            expanded ? collapse() : expand()
        } label: {
            Image(systemName: triggerIcon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(themeManager.textPrimary)
                .frame(width: 40, height: 40)
                .rotationEffect(.degrees(expanded ? 90 : 0))
                .contentShape(Rectangle())
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 1.06))
        .background {
            GlassSurface(cornerRadius: 20, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(Capsule())
        .accessibilityLabel("更多")
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(expanded ? "已展开" : "已收起")
        .accessibilityAction { expanded ? collapse() : expand() }
    }

    private var neck: some View {
        Capsule()
            .fill(
                themeManager.liquidGlassEnabled
                    ? AnyShapeStyle(themeManager.glassMaterial)
                    : AnyShapeStyle(themeManager.surfacePrimary)
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
            .frame(width: 22, height: neckVisible ? 14 : 0)
            .opacity(neckVisible ? 1 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.8), value: neckVisible)
    }

    private var menu: some View {
        ZStack {
            if submenu == nil {
                mainPage
                    .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            } else {
                subPage
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.vertical, 4)
        .frame(width: 190)
        .liquidGlassSurface(cornerRadius: 14, clear: true, live: true, interactive: true, showsRim: true)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: submenu == nil)
    }


    private var mainPage: some View {
        let firstDestructive = actions.first { $0.destructive }?.id
        return VStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                if action.destructive, action.id == firstDestructive {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 0.5)
                        .padding(.horizontal, 10)
                }
                mainRow(action)
                    .opacity(itemsAppeared ? 1 : 0)
                    .offset(y: itemsAppeared ? 0 : 9)
                    .blur(radius: itemsAppeared ? 0 : 2.5)
                    .animation(
                        reduceMotion ? nil : .easeOut(duration: 0.2).delay(Double(index) * 0.045),
                        value: itemsAppeared
                    )
            }
        }
    }

    private func mainRow(_ action: GlassMenuAction) -> some View {
        let hasChildren = action.children?.isEmpty == false
        return Button {
            Haptics.soft()
            if hasChildren {
                openSubmenu(action)
            } else {
                SoundEffects.play(.tap)
                onSelect?(action)
                action.action?()
                collapse()
            }
        } label: {
            HStack(spacing: 10) {
                if let icon = action.icon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(action.destructive ? ThemeManager.shared.statusDanger : themeManager.textSecondary)
                        .frame(width: 16)
                }
                Text(action.label)
                    .font(.app(size: 14))
                    .foregroundStyle(action.destructive ? ThemeManager.shared.statusDanger : themeManager.textPrimary)
                Spacer(minLength: 0)
                if hasChildren {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary.opacity(0.7))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(action.label)
        .accessibilityHint(hasChildren ? "含子菜单" : "")
    }


    private var subPage: some View {
        Group {
            if let sub = submenu {
                VStack(spacing: 0) {
                    Button {
                        Haptics.soft()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            submenu = nil
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(themeManager.textSecondary)
                            Text(sub.title)
                                .font(.app(size: 13, weight: .semibold))
                                .foregroundStyle(themeManager.textPrimary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 0.5)
                        .padding(.horizontal, 10)

                    ForEach(sub.items) { item in
                        Button {
                            Haptics.soft()
                            SoundEffects.play(.tap)
                            onSelect?(item)
                            item.action?()
                            collapse()
                        } label: {
                            Text(item.label)
                                .font(.app(size: 14))
                                .foregroundStyle(themeManager.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 26)
                                .frame(height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.label)
                    }
                }
                .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
    }


    private func openSubmenu(_ action: GlassMenuAction) {
        guard let children = action.children, !children.isEmpty else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            submenu = (action.label, children)
        }
    }

    private func expand() {
        guard !expanded else { return }
        SoundEffects.play(.pop)
        expanded = true
        guard !reduceMotion else {
            itemsAppeared = true
            return
        }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.8).delay(0.06)) {
            neckVisible = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(.easeOut(duration: 0.16)) {
                neckVisible = false
            }
            itemsAppeared = true
        }
    }

    private func collapse() {
        guard expanded else { return }
        SoundEffects.play(.dismiss)
        itemsAppeared = false
        neckVisible = false
        withAnimation(.easeOut(duration: 0.12)) {
            submenu = nil
        }
        expanded = false
    }
}

#Preview("GlassMenu · 子菜单") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager

        var body: some View {
            ZStack {
                LiquidLensGrid(cols: 13, rows: 9, cell: 40, lineColor: .primary.opacity(0.1))
                    .liquidLens(cornerRadius: 24, rim: 30, strength: 14)

                GlassMenu(actions: [
                    GlassMenuAction(id: "save", label: "Save to library", icon: "heart"),
                    GlassMenuAction(id: "share", label: "Share", icon: "square.and.arrow.up"),
                    GlassMenuAction(id: "download", label: "Download", icon: "arrow.down"),
                    GlassMenuAction(id: "move", label: "Move to", icon: "folder.badge.plus", children: [
                        GlassMenuAction(id: "fav", label: "Favourites"),
                        GlassMenuAction(id: "archive", label: "Archive"),
                        GlassMenuAction(id: "new", label: "New folder…"),
                    ]),
                    GlassMenuAction(id: "delete", label: "Delete", icon: "trash", destructive: true),
                ])
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
