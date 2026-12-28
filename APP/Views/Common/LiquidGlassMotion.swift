import SwiftUI
import UIKit
extension View {
    @ViewBuilder
    func glassOnChange<V: Equatable>(of value: V, perform: @escaping (V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            onChange(of: value) { _, newValue in perform(newValue) }
        } else {
            onChange(of: value, perform: perform)
        }
    }
}
@MainActor
final class SweepCenter: ObservableObject {
    static let shared = SweepCenter()

    enum Origin: Equatable {
        case left, right, top, bottom, center
        case point(CGPoint)
    }

    struct Request: Identifiable {
        let id = UUID()
        let origin: Origin
        let colors: [Color]
    }

    static let defaultColors: [Color] = [
        Color(hex: "#0B3FB8"), Color(hex: "#0A6CFF"),
        Color(hex: "#5AA9FF"), Color(hex: "#D6E9FF")
    ]

    @Published var active: Request?
    @Published private(set) var leanActive = false

    private var leanOrigin: Origin = .center
    private var leanOwner: UUID?

    private var pendingChange: (() -> Void)?
    private var changeDone = false

    func sweep(
        from origin: Origin = .right,
        colors: [Color] = [],
        work: @escaping () async -> Void,
        change: @escaping () -> Void
    ) {
        let palette = colors.isEmpty ? Self.defaultColors : colors
        guard active == nil else {
            change()
            Task { await work() }
            return
        }
        changeDone = false
        pendingChange = change
        active = Request(origin: origin, colors: palette)
        Task { await work() }
    }

    func beginLean(id: UUID, origin: Origin) {
        leanOwner = id
        leanOrigin = origin
        if !leanActive { leanActive = true }
    }

    func endLean(id: UUID? = nil) {
        if let id, leanOwner != id { return }
        leanOwner = nil
        if leanActive { leanActive = false }
    }

    func leanPoint(in size: CGSize) -> CGPoint? {
        guard leanActive, size.width > 0, size.height > 0 else { return nil }
        switch leanOrigin {
        case .left: return CGPoint(x: 0, y: size.height / 2)
        case .right: return CGPoint(x: size.width, y: size.height / 2)
        case .top: return CGPoint(x: size.width / 2, y: 0)
        case .bottom: return CGPoint(x: size.width / 2, y: size.height)
        case .center: return CGPoint(x: size.width / 2, y: size.height / 2)
        case .point(let point): return point
        }
    }

    fileprivate func coverPoint() {
        if leanActive { leanActive = false }
        guard !changeDone else { return }
        changeDone = true
        pendingChange?()
        pendingChange = nil
    }

    fileprivate func finish(id: UUID) {
        guard active?.id == id else { return }
        active = nil
        if leanActive { leanActive = false }
        if !changeDone {
            changeDone = true
            pendingChange?()
            pendingChange = nil
        }
    }
}

struct LiquidGlassSweepHost: ViewModifier {
    @ObservedObject private var center = SweepCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hostSize: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { hostSize = proxy.size }
                        .onChange(of: proxy.size) { _, size in hostSize = size }
                }
            }
            .scaleEffect(
                leanScale,
                anchor: leanAnchor
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.86),
                value: center.leanActive
            )
            .overlay {
                if let request = center.active {
                    SweepWaveView(request: request)
                        .ignoresSafeArea()
                }
            }
    }

    private var leanScale: CGFloat {
        guard center.leanActive, !reduceMotion else { return 1 }
        return 0.986
    }

    private var leanAnchor: UnitPoint {
        guard let point = center.leanPoint(in: hostSize) else { return .center }
        return UnitPoint(
            x: min(max(point.x / hostSize.width, 0), 1),
            y: min(max(point.y / hostSize.height, 0), 1)
        )
    }
}

struct SweepWaveView: View {
    let request: SweepCenter.Request
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var faded = false

    private let bandGap: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let origin = resolvedOrigin(in: geo.size)
            let paleBase = max(maxCornerDistance(origin: origin, size: geo.size) - bandGap * CGFloat(request.colors.count - 1), 40)
            ZStack {
                ForEach(Array(request.colors.enumerated()), id: \.offset) { index, color in
                    let radius = paleBase + bandGap * CGFloat(index)
                    Circle()
                        .fill(color)
                        .frame(width: radius * 2 * progress, height: radius * 2 * progress)
                        .position(origin)
                }
            }
        }
        .opacity(faded ? 0 : 1)
        .allowsHitTesting(false)
        .onAppear {
            if reduceMotion {
                Task { @MainActor in
                    SweepCenter.shared.coverPoint()
                    SweepCenter.shared.finish(id: request.id)
                }
                return
            }
            withAnimation(.easeOut(duration: 0.55)) {
                progress = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                Task { @MainActor in SweepCenter.shared.coverPoint() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    withAnimation(.easeInOut(duration: 0.45)) {
                        faded = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.46) {
                        Task { @MainActor in SweepCenter.shared.finish(id: request.id) }
                    }
                }
            }
        }
    }

    private func resolvedOrigin(in size: CGSize) -> CGPoint {
        switch request.origin {
        case .left: return CGPoint(x: 0, y: size.height / 2)
        case .right: return CGPoint(x: size.width, y: size.height / 2)
        case .top: return CGPoint(x: size.width / 2, y: 0)
        case .bottom: return CGPoint(x: size.width / 2, y: size.height)
        case .center: return CGPoint(x: size.width / 2, y: size.height / 2)
        case .point(let point): return point
        }
    }

    private func maxCornerDistance(origin: CGPoint, size: CGSize) -> CGFloat {
        max(
            hypot(origin.x, origin.y),
            hypot(size.width - origin.x, origin.y),
            hypot(origin.x, size.height - origin.y),
            hypot(size.width - origin.x, size.height - origin.y)
        )
    }
}

extension View {
    public func liquidGlassSweepHost() -> some View { modifier(LiquidGlassSweepHost()) }
}
@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()
    struct Item: Identifiable {
        let id = UUID()
        var title: String
        var description: String?
        var icon: String
        var tint: Color
        var action: (String, () -> Void)?
    }
    @Published var items: [Item] = []
    @Published var expanded = false
    private var timers: [UUID: DispatchWorkItem] = [:]
    enum ARRIVE {
        static let wait: Double = 0.5
        static let from: CGFloat = 0.8
        static let stiffness: Double = 256
        static let damping: Double = 19.2
        static let haze: CGFloat = 40
        static let lifetime: Double = 5.0
    }
    private var arriveSpring: Animation {
        .spring(response: 0.26, dampingFraction: 0.66)
    }
    func show(
        _ title: String,
        description: String? = nil,
        icon: String = "info.circle.fill",
        tint: Color = .blue,
        action: (String, () -> Void)? = nil
    ) {
        let item = Item(title: title, description: description, icon: icon, tint: tint, action: action)
        withAnimation(arriveSpring) {
            items.append(item)
            if items.count > 8 { items.removeFirst() }
        }
        let timer = DispatchWorkItem { [weak self] in
            self?.dismiss(item.id)
        }
        timers[item.id] = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + ARRIVE.lifetime, execute: timer)
    }
    func success(_ title: String, description: String? = nil) {
        show(title, description: description, icon: "checkmark.circle.fill", tint: ThemeManager.shared.statusSuccess)
    }
    func error(_ title: String, description: String? = nil) {
        show(title, description: description, icon: "xmark.octagon.fill", tint: ThemeManager.shared.statusDanger)
    }
    func warning(_ title: String, description: String? = nil) {
        show(title, description: description, icon: "exclamationmark.triangle.fill", tint: ThemeManager.shared.statusWarning)
    }
    func promise(
        _ task: Task<Void, Never>,
        loading: String,
        success: String,
        error: String
    ) {
        show(loading, icon: "hourglass.circle.fill", tint: .blue)
        Task { @MainActor [weak self] in
            await task.value
            guard let self else { return }
            if let last = items.last, last.title == loading {
                items.removeLast()
            }
            self.success(success)
        }
    }
    func dismiss(_ id: UUID) {
        timers[id]?.cancel()
        timers[id] = nil
        withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
            items.removeAll { $0.id == id }
        }
        if items.isEmpty { expanded = false }
    }
    func clear() {
        timers.values.forEach { $0.cancel() }
        timers.removeAll()
        withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
            items.removeAll()
        }
        expanded = false
    }
}
struct LiquidGlassToasterHost: ViewModifier {
    @ObservedObject private var center = ToastCenter.shared
    @Environment(ThemeManager.self) private var themeManager
    var headerTitle: String? = nil
    @State private var pageLean: CGFloat = 0
    @State private var ripple: CGFloat = 0
    @State private var rippleOpacity: Double = 0
    func body(content: Content) -> some View {
        content
            .scaleEffect(1 - 0.012 * pageLean)
            .offset(y: -4 * pageLean)
            .overlay(alignment: .top) {
                if !center.items.isEmpty {
                    toastStack
                        .transition(.opacity)
                }
            }
            .overlay {
                Circle()
                    .strokeBorder(Color.white.opacity(0.4), lineWidth: 1.5)
                    .frame(width: 30, height: 30)
                    .scaleEffect(1 + ripple * 3)
                    .opacity(rippleOpacity)
                    .position(x: UIScreen.main.bounds.width / 2, y: 110)
                    .allowsHitTesting(false)
            }
    }
    @ViewBuilder
    private var toastStack: some View {
        let visible = center.expanded ? center.items : Array(center.items.suffix(3))
        VStack(spacing: 8) {
            if center.expanded {
                HStack {
                    Text(headerTitle ?? "notifications".localized)
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                    Spacer(minLength: 0)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                HStack(spacing: 8) {
                    LiquidGlassButton(title: "toasts_collapse".localized, systemImage: "chevron.up") {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            center.expanded = false
                        }
                    }
                    LiquidGlassButton(title: "clear_all".localized, systemImage: "trash", tint: ThemeManager.shared.statusDanger) {
                        center.clear()
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            ForEach(Array(visible.enumerated().reversed()), id: \.element.id) { pair in
                let index = pair.offset
                let item = pair.element
                toastCard(item: item)
                    .scaleEffect(1 - CGFloat(visible.count - 1 - index) * 0.05, anchor: .top)
                    .opacity(index == visible.count - 1 || center.expanded ? 1 : 0.55)
                    .onTapGesture {
                        guard !center.expanded, index == visible.count - 1, visible.count > 1 else { return }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            center.expanded = true
                        }
                    }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .onAppear(perform: greet)
        .onChange(of: center.items.count) { oldCount, newCount in
            if newCount > oldCount { greet() }
        }
    }
    private func greet() {
        guard pageLean == 0 else { return }
        let leanIn = 0.38
        withAnimation(.easeOut(duration: leanIn)) {
            pageLean = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + leanIn * 0.7) {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.6)) {
                pageLean = 0
            }
            rippleOpacity = 0.5
            withAnimation(.easeOut(duration: 0.26)) {
                ripple = 1
                rippleOpacity = 0
            }
        }
    }
    @ViewBuilder
    private func toastCard(item: ToastCenter.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon)
                .font(.app(size: 18, weight: .semibold))
                .foregroundColor(item.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.app(size: 14, weight: .semibold))
                if let description = item.description {
                    Text(description)
                        .font(.app(size: 12))
                        .opacity(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let (label, handler) = item.action {
                Button {
                    handler()
                    center.dismiss(item.id)
                } label: {
                    Text(label)
                        .font(.app(size: 13, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                }
                .buttonStyle(.plain)
            }
            Button {
                center.dismiss(item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.app(size: 11, weight: .semibold))
                    .opacity(0.5)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background {
            GlassSurface(cornerRadius: 16, showsHighlight: true) {
                Color.clear
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 12, y: 5)
        .transition(.asymmetric(
            insertion: .scale(scale: ToastCenter.ARRIVE.from, anchor: .top).combined(with: .opacity),
            removal: .opacity
        ))
        .gesture(
            DragGesture(minimumDistance: 8)
                .onEnded { value in
                    if abs(value.translation.width) > 80 || value.translation.height > 60 {
                        center.dismiss(item.id)
                    }
                }
        )
    }
}
extension View {
    public func liquidGlassToasterHost() -> some View {
        modifier(LiquidGlassToasterHost())
    }
}
struct LiquidGlassAccordion<Item: Identifiable>: View {
    let items: [Item]
    let title: (Item) -> String
    let content: (Item) -> String
    var singleOpen: Bool = true
    @State private var openIDs: Set<Item.ID> = []
    var body: some View {
        VStack(spacing: 10) {
            ForEach(items) { item in
                tile(item: item)
            }
        }
    }
    private func isOpen(_ item: Item) -> Bool {
        openIDs.contains(item.id)
    }
    @ViewBuilder
    private func tile(item: Item) -> some View {
        let open = isOpen(item)
        VStack(alignment: .leading, spacing: 10) {
            Button {
                toggle(item)
            } label: {
                HStack {
                    Text(title(item))
                        .font(.app(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.app(size: 13, weight: .semibold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .opacity(0.55)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                Text(content(item))
                    .font(.app(size: 13))
                    .opacity(0.78)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .top)),
                        removal: .opacity
                    ))
                    .modifier(PartBlurClear())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GlassSurface(cornerRadius: open ? 22 : 16, showsHighlight: true) {
                Color.clear
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.7), value: openIDs)
    }
    private func toggle(_ item: Item) {
        if isOpen(item) {
            openIDs.remove(item.id)
        } else {
            if singleOpen {
                openIDs = [item.id]
            } else {
                openIDs.insert(item.id)
            }
        }
    }
}
struct PartBlurClear: ViewModifier {
    @State private var blurred = true
    func body(content: Content) -> some View {
        content
            .blur(radius: blurred ? 6 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.25)) {
                    blurred = false
                }
            }
    }
}

#Preview("GlassToaster · 通知堆叠") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager
        @State private var count = 0
        private let news: [(String, String, String, String)] = [
            ("Event created", "Friday, June 12 at 10:00", "Undo", "bell.badge.fill"),
            ("Message sent", "To the whole design team", "Undo", "paperplane.fill"),
            ("Hollis joined the board", "They can edit the launch plan", "Open", "person.fill.checkmark"),
            ("Invoice sent", "Inès Moreau · $240.00", "View", "doc.text.fill"),
        ]

        private func notify() {
            let item = news[count % news.count]
            count += 1
            ToastCenter.shared.show(
                item.0,
                description: item.1,
                icon: item.3,
                tint: .blue,
                action: (item.2, {})
            )
        }

        var body: some View {
            ZStack {
                LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                    .liquidLens(cornerRadius: 28, rim: 30, strength: 14)

                GlassButton(
                    title: "Notify",
                    size: .lg,
                    icon: "bell",
                    iconPosition: .start,
                    action: notify
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
            .liquidGlassToasterHost()
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
