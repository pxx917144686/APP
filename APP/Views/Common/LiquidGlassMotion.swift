import SwiftUI
import UIKit
enum SweepPhase: Equatable {
    case idle
    case gather
    case sweep
}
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
        var origin: Origin
        var colors: [Color]
        var change: () -> Void
    }
    @Published var active: Request?
    @Published var phase: SweepPhase = .idle
    private var running = false
    func sweep(
        from origin: Origin = .right,
        colors: [Color] = SweepPalette.default,
        work: @escaping () async -> Void,
        change: @escaping () -> Void
    ) {
        guard !running else {
            change()
            Task { await work() }
            return
        }
        running = true
        let request = Request(origin: origin, colors: colors, change: change)
        Task { @MainActor in
            self.active = request
            self.phase = .gather
            try? await Task.sleep(nanoseconds: 40_000_000)
            await work()
            self.phase = .sweep
        }
    }
    fileprivate func finished() {
        running = false
        active = nil
        phase = .idle
    }
}
enum SweepPalette {
    static let `default`: [Color] = [
        Color(hex: "#2f6bff"),
        Color(hex: "#18c8ff"),
        Color(hex: "#5b3dff"),
        Color(hex: "#19e0c4")
    ]
}
struct LiquidGlassSweepHost: ViewModifier {
    @ObservedObject private var center = SweepCenter.shared
    @State private var lean: CGFloat = 0
    @State private var progress: CGFloat = 0
    @State private var bandVisible = false
    @State private var sweepBlur: CGFloat = 0
    private let gatherDuration: Double = 0.22
    private let gatherShare: CGFloat = 0.32
    private let snapDuration: Double = 0.18
    private let releaseDuration: Double = 0.12
    private let bandDuration: Double = 1.2
    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let leanVector = leanVector(in: proxy.size)
            content
                .offset(x: leanVector.width * lean, y: leanVector.height * lean)
                .scaleEffect(1 - 0.06 * lean)
                .blur(radius: sweepBlur)
                .overlay {
                    if bandVisible, let request = center.active {
                        GeometryReader { geo in
                            band(
                                colors: request.colors,
                                origin: request.origin,
                                travel: progress,
                                length: bandLength(in: proxy.size)
                            )
                            .frame(width: geo.size.width, height: geo.size.height)
                            .offset(x: bandOffset(travel: progress, screen: geo.size, origin: request.origin).x,
                                    y: bandOffset(travel: progress, screen: geo.size, origin: request.origin).y)
                        }
                        .allowsHitTesting(false)
                    }
                }
        }
        .glassOnChange(of: center.phase) { phase in
            switch phase {
            case .gather:
                playGather()
            case .sweep:
                playSweep()
            case .idle:
                break
            }
        }
    }
    private func playGather() {
        withAnimation(.easeOut(duration: gatherDuration)) {
            lean = gatherShare
        }
    }
    private func playSweep() {
        withAnimation(.easeInOut(duration: snapDuration)) {
            lean = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + snapDuration * 0.9) { [weak center] in
            center?.active?.change()
            bandVisible = true
            progress = 0
            withAnimation(.easeOut(duration: releaseDuration)) {
                lean = 0
                sweepBlur = 1.5
            }
            driveBand()
        }
    }
    private func driveBand() {
        let start = ContinuousClock.now
        let clock = ContinuousClock()
        func step() {
            let elapsed = clock.now - start
            let comps = elapsed.components
            let secs = Double(comps.seconds) + Double(comps.attoseconds) / 1e18
            let k = min(1, CGFloat(secs / bandDuration))
            progress = 1 - pow(1 - k, 2.4)
            sweepBlur = max(0, 1.5 * pow(1 - k, 1.2))
            if k >= 1 {
                bandVisible = false
                sweepBlur = 0
                center.finished()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: step)
            }
        }
        step()
    }
    private func leanVector(in size: CGSize) -> CGSize {
        guard let request = center.active else { return .zero }
        let distance = min(size.width, size.height) * 0.16
        switch request.origin {
        case .left: return CGSize(width: distance, height: 0)
        case .right: return CGSize(width: -distance, height: 0)
        case .top: return CGSize(width: 0, height: distance)
        case .bottom: return CGSize(width: 0, height: -distance)
        case .center: return .zero
        case .point(let p):
            let cx = size.width / 2, cy = size.height / 2
            let dx = p.x - cx, dy = p.y - cy
            let len = max(hypot(dx, dy), 1)
            return CGSize(width: -distance * dx / len, height: -distance * dy / len)
        }
    }
    private func bandLength(in size: CGSize) -> CGFloat {
        max(size.width, size.height) * 0.55
    }
    private func isRadial(_ origin: SweepCenter.Origin) -> Bool {
        switch origin {
        case .center, .point: return true
        default: return false
        }
    }
    private func bandOffset(travel: CGFloat, screen: CGSize, origin: SweepCenter.Origin) -> CGPoint {
        let length = bandLength(in: screen)
        let total = max(screen.width, screen.height) + length
        let d = -length + travel * total
        switch origin {
        case .left: return CGPoint(x: d, y: 0)
        case .right: return CGPoint(x: screen.width - d - length, y: 0)
        case .top: return CGPoint(x: 0, y: d)
        case .bottom: return CGPoint(x: 0, y: screen.height - d - length)
        case .center: return CGPoint(x: screen.width / 2, y: screen.height / 2)
        case .point(let p): return p
        }
    }
    private func band(colors: [Color], origin: SweepCenter.Origin, travel: CGFloat, length: CGFloat) -> some View {
        if isRadial(origin) {
            let radius = length * 2.2 * travel
            return AnyView(
                Circle()
                    .fill(
                        RadialGradient(
                            colors: colors.map { $0.opacity(0.55) },
                            center: .center,
                            startRadius: radius * 0.6,
                            endRadius: max(radius, 1)
                        )
                    )
                    .frame(width: radius * 2, height: radius * 2)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.8), lineWidth: 2)
                            .frame(width: radius * 2, height: radius * 2)
                    )
                    .opacity(Double(pow(1 - travel, 0.7)))
            )
        }
        if case .point = origin { return AnyView(EmptyView()) }
        let horizontal = origin == .left || origin == .right
        var stops: [Gradient.Stop] = []
        let n = 14
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n)
            let d = abs(t - 0.82) / 0.82
            let crest = exp(-pow(d, 2) * 28)
            let color = colors[min(colors.count - 1, Int(t * CGFloat(colors.count)))]
            stops.append(.init(color: color.opacity(Double(crest)), location: t))
        }
        stops.append(.init(color: Color.white.opacity(0.85), location: 0.86))
        stops.append(.init(color: Color.clear, location: 0.94))
        return AnyView(
            Rectangle()
                .fill(
                    LinearGradient(
                        stops: stops,
                        startPoint: horizontal ? UnitPoint(x: 0, y: 0.5) : UnitPoint(x: 0.5, y: 0),
                        endPoint: horizontal ? UnitPoint(x: 1, y: 0.5) : UnitPoint(x: 0.5, y: 1)
                    )
                )
                .frame(width: horizontal ? length : nil, height: horizontal ? nil : length)
                .opacity(Double(pow(1 - travel, 1.2)))
        )
    }
}
extension View {
    public func liquidGlassSweepHost() -> some View {
        modifier(LiquidGlassSweepHost())
    }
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
    var headerTitle: String = "Notifications"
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
                    Text(headerTitle)
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                    Spacer(minLength: 0)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                HStack(spacing: 8) {
                    LiquidGlassButton(title: "收起", systemImage: "chevron.up") {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            center.expanded = false
                        }
                    }
                    LiquidGlassButton(title: "清空", systemImage: "trash", tint: ThemeManager.shared.statusDanger) {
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
        .glassOnChange(of: center.items.count) { _ in greet() }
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
                    .liquidLens(cornerRadius: 24, rim: 30, strength: 14)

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
