import SwiftUI
import UIKit
import Foundation

struct MaterialMotionLabView: View {
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                ContainerTransformDemo()
                SharedAxisDemo()
                SpringPhysicsDemo()
                ExpressiveDemo()
                ZoomTransitionDemo()
                PredictiveBackDemo()
                MotionTokensDemo()
                footer
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Motion Lab")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MATERIAL 3 · EXPRESSIVE")
                .font(.app(size: 10, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(theme.accentColor)
            Text("Motion is a parameter, not a decoration")
                .font(.app(size: 24, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Tap, drag, tune. Every effect below runs on real springs and real transitions, not a video.")
                .font(.app(size: 13))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 2)
    }

    private var footer: some View {
        Text("Spring parameters map to Animation.interpolatingSpring(stiffness:damping:). Container transform maps to matchedGeometryEffect.")
            .font(.app(size: 11))
            .foregroundStyle(theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }
}

private struct LabCard<Content: View>: View {
    let index: String
    let title: String
    let subtitle: String
    let content: Content
    @EnvironmentObject private var theme: ThemeManager

    init(index: String, title: String, subtitle: String, @ViewBuilder content: () -> Content) {
        self.index = index
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(index)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(theme.accentColor.opacity(0.14), in: Capsule())
                Text(title)
                    .font(.app(size: 16, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Spacer(minLength: 0)
            }
            Text(subtitle)
                .font(.app(size: 12.5))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            content
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(theme.borderSecondary, lineWidth: 0.5)
        )
    }
}

private struct MailItem: Identifiable {
    let id: Int
    let title: String
    let subtitle: String
    let body: String
    let tint: Color
}

struct ContainerTransformDemo: View {
    @Namespace private var ns
    @State private var selected: MailItem?
    @State private var drag: CGFloat = 0
    @EnvironmentObject private var theme: ThemeManager

    private let items: [MailItem] = [
        MailItem(id: 0, title: "Design review", subtitle: "Tomorrow 10:00 · Room B", body: "Bring the latest motion spec and two prototypes. Focus on transition timing and spring parameters.", tint: .purple),
        MailItem(id: 1, title: "Release 1.4", subtitle: "Rollout 20% · staged", body: "Expressive components and motion tokens ship behind a flag. Regression focus on foldable navigation.", tint: .pink),
        MailItem(id: 2, title: "User interviews", subtitle: "Friday 15:30 · Remote", body: "Three heavy users. Watch for continuity from list to detail and predictability of the back gesture.", tint: .teal)
    ]

    var body: some View {
        LabCard(index: "01", title: "Container transform", subtitle: "Tap a row, then drag the detail down. The row and the detail are one container at two sizes.") {
            ZStack {
                VStack(spacing: 6) {
                    ForEach(items) { item in
                        row(item)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)

                if let item = selected {
                    detail(item)
                        .zIndex(2)
                }
            }
            .frame(height: 340)
            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func row(_ item: MailItem) -> some View {
        Button {
            drag = 0
            withAnimation(.spring(response: 0.46, dampingFraction: 0.88)) {
                selected = item
            }
        } label: {
            HStack(spacing: 11) {
                Circle()
                    .fill(item.tint.opacity(0.22))
                    .frame(width: 38, height: 38)
                    .overlay(
                        Text(String(item.title.prefix(1)))
                            .font(.app(size: 15, weight: .semibold))
                            .foregroundStyle(item.tint)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.app(size: 14, weight: .medium))
                        .foregroundStyle(theme.textPrimary)
                    Text(item.subtitle)
                        .font(.app(size: 11.5))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .matchedGeometryEffect(id: item.id, in: ns, isSource: selected == nil)
    }

    private func detail(_ item: MailItem) -> some View {
        let progress = min(max(drag / 240, 0), 1)
        let radius = 20 + 8 * (1 - progress)
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                item.tint.opacity(0.85)
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                        selected = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.black.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(12)
            }
            .frame(height: 96)

            VStack(alignment: .leading, spacing: 8) {
                Text(item.title)
                    .font(.app(size: 20, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Text(item.body)
                    .font(.app(size: 13))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Drag down to dismiss")
                    .font(.app(size: 11))
                    .foregroundStyle(theme.textTertiary)
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme.borderSecondary, lineWidth: 0.5)
        )
        .scaleEffect(1 - 0.05 * progress)
        .offset(y: drag)
        .matchedGeometryEffect(id: item.id, in: ns, isSource: selected != nil)
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    drag = max(0, value.translation.height)
                }
                .onEnded { value in
                    if value.translation.height > 100 || value.predictedEndTranslation.height > 220 {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) {
                            drag = 0
                            selected = nil
                        }
                    } else {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                            drag = 0
                        }
                    }
                }
        )
    }
}

private struct AxisPage: Identifiable {
    let id: Int
    let title: String
    let meta: String
    let color: Color
}

private struct AxisOffset: ViewModifier {
    let x: CGFloat
    let y: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .offset(x: x, y: y)
            .opacity(opacity)
    }
}

struct SharedAxisDemo: View {
    private enum Axis: String, CaseIterable, Identifiable {
        case x = "X"
        case y = "Y"
        case z = "Z"
        case fade = "Fade"

        var id: String { rawValue }
    }

    @State private var axis: Axis = .x
    @State private var page = 0
    @EnvironmentObject private var theme: ThemeManager

    private let pages: [AxisPage] = [
        AxisPage(id: 0, title: "Today", meta: "3 tasks", color: .purple),
        AxisPage(id: 1, title: "This week", meta: "12 tasks", color: .pink),
        AxisPage(id: 2, title: "All", meta: "48 tasks", color: .teal)
    ]

    var body: some View {
        LabCard(index: "02", title: "Shared axis", subtitle: "X for siblings, Y for hierarchy, Z for depth. Fade through only when nothing connects the two screens.") {
            VStack(spacing: 14) {
                ZStack {
                    pageView(pages[page])
                        .id(page)
                        .transition(transition)
                }
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .animation(.spring(response: 0.36, dampingFraction: 0.92), value: page)

                HStack(spacing: 6) {
                    ForEach(Axis.allCases) { item in
                        Button {
                            axis = item
                            page = (page + 1) % pages.count
                        } label: {
                            Text(item.rawValue)
                                .font(.app(size: 12, weight: .medium))
                                .foregroundStyle(axis == item ? theme.accentColor : theme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(axis == item ? theme.accentColor.opacity(0.16) : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    page = (page + 1) % pages.count
                } label: {
                    Text("Next page")
                        .font(.app(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var transition: AnyTransition {
        switch axis {
        case .x:
            return .asymmetric(
                insertion: .modifier(active: AxisOffset(x: 80, y: 0, opacity: 0), identity: AxisOffset(x: 0, y: 0, opacity: 1)),
                removal: .modifier(active: AxisOffset(x: -80, y: 0, opacity: 0), identity: AxisOffset(x: 0, y: 0, opacity: 1))
            )
        case .y:
            return .asymmetric(
                insertion: .modifier(active: AxisOffset(x: 0, y: 56, opacity: 0), identity: AxisOffset(x: 0, y: 0, opacity: 1)),
                removal: .modifier(active: AxisOffset(x: 0, y: -56, opacity: 0), identity: AxisOffset(x: 0, y: 0, opacity: 1))
            )
        case .z:
            return .asymmetric(
                insertion: .scale(scale: 0.8).combined(with: .opacity),
                removal: .scale(scale: 1.08).combined(with: .opacity)
            )
        case .fade:
            return .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.96)),
                removal: .opacity
            )
        }
    }

    private func pageView(_ item: AxisPage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            item.color
                .frame(height: 78)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.app(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(item.meta)
                            .font(.app(size: 11))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(14)
                }

            VStack(alignment: .leading, spacing: 9) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 190, height: 8)
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 150, height: 8)
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 172, height: 8)
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 110, height: 8)
            }
            .padding(14)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }
}

private struct SpringMetrics {
    let samples: [Double]
    let zeta: Double
    let duration: Double
    let overshoot: Double
}

private func springMetrics(stiffness: Double, damping: Double, mass: Double = 1) -> SpringMetrics {
    let w0 = sqrt(stiffness / mass)
    let zeta = damping / (2 * sqrt(stiffness * mass))
    var tEnd: Double

    if zeta < 1 {
        let wd = w0 * sqrt(1 - zeta * zeta)
        tEnd = max(log(200) / (zeta * w0), .pi / wd)
    } else if abs(zeta - 1) < 0.01 {
        tEnd = 7 / w0
    } else {
        tEnd = 7 / (w0 * (zeta - sqrt(zeta * zeta - 1)))
    }

    tEnd = min(max(tEnd, 0.18), 1.4)

    var samples: [Double] = []
    var peak = 0.0
    let count = 48

    for i in 0...count {
        let t = Double(i) / Double(count) * tEnd
        var x: Double

        if zeta < 1 {
            let wd = w0 * sqrt(1 - zeta * zeta)
            x = 1 - exp(-zeta * w0 * t) * (cos(wd * t) + zeta * w0 / wd * sin(wd * t))
        } else if abs(zeta - 1) < 0.01 {
            x = 1 - exp(-w0 * t) * (1 + w0 * t)
        } else {
            let s = sqrt(zeta * zeta - 1)
            let r1 = -w0 * (zeta - s)
            let r2 = -w0 * (zeta + s)
            let c1 = r2 / (r1 - r2)
            let c2 = -r1 / (r1 - r2)
            x = 1 + c1 * exp(r1 * t) + c2 * exp(r2 * t)
        }

        samples.append(x)
        peak = max(peak, x)
    }

    samples[count] = 1

    return SpringMetrics(
        samples: samples,
        zeta: zeta,
        duration: tEnd * 1000,
        overshoot: max(0, (peak - 1) * 100)
    )
}

struct SpringPhysicsDemo: View {
    @State private var stiffness: Double = 380
    @State private var damping: Double = 30
    @State private var expanded = false
    @EnvironmentObject private var theme: ThemeManager

    private var metrics: SpringMetrics {
        springMetrics(stiffness: stiffness, damping: damping)
    }

    var body: some View {
        LabCard(index: "03", title: "Spring physics", subtitle: "M3 Expressive describes motion with stiffness and damping, not a fixed curve. Tune it and watch the overshoot.") {
            VStack(spacing: 14) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 4)
                            .padding(.horizontal, 4)
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.accentColor)
                            .frame(width: 44, height: 44)
                            .offset(x: expanded ? max(0, geo.size.width - 44) : 0)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 64)
                .animation(.interpolatingSpring(stiffness: stiffness, damping: damping), value: expanded)

                curve

                VStack(spacing: 10) {
                    sliderRow("Stiffness", value: $stiffness, range: 60...1400, step: 10, display: "\(Int(stiffness))")
                    sliderRow("Damping", value: $damping, range: 4...90, step: 1, display: "\(Int(damping))")
                }

                HStack(spacing: 8) {
                    metric("ZETA", String(format: "%.2f", metrics.zeta))
                    metric("SETTLE", "\(Int(metrics.duration))ms")
                    metric("OVERSHOOT", String(format: "%.1f%%", metrics.overshoot))
                }

                Button {
                    replay()
                } label: {
                    Text("Play")
                        .font(.app(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var curve: some View {
        GeometryReader { geo in
            let pts = metrics.samples
            let baseY = geo.size.height * (1 - CGFloat(1 / 1.3))
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: baseY))
                    path.addLine(to: CGPoint(x: geo.size.width, y: baseY))
                }
                .stroke(theme.textTertiary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                Path { path in
                    for (index, value) in pts.enumerated() {
                        let x = geo.size.width * CGFloat(index) / CGFloat(pts.count - 1)
                        let y = geo.size.height * (1 - CGFloat(value / 1.3))
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(theme.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .padding(.vertical, 6)
        }
        .frame(height: 96)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, display: String) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                    .font(.app(size: 12))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                Text(display)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textPrimary)
            }
            Slider(value: value, in: range, step: step, onEditingChanged: { editing in
                if !editing {
                    replay()
                }
            })
            .tint(theme.accentColor)
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(theme.textTertiary)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func replay() {
        withAnimation(.interpolatingSpring(stiffness: stiffness, damping: damping)) {
            expanded.toggle()
        }
    }
}

struct ExpressiveDemo: View {
    @State private var shapeIndex = 0
    @State private var selected = 0
    @State private var showSheet = false
    @EnvironmentObject private var theme: ThemeManager

    private let radii: [CGFloat] = [50, 34, 24, 14, 8, 40]
    private let labels = ["Follow", "Save", "Like"]
    private let icons = ["heart.fill", "bookmark.fill", "hand.thumbsup.fill"]

    var body: some View {
        LabCard(index: "04", title: "Expressive components", subtitle: "Shape carries state: the selected segment expands, neighbours settle back, the container morphs on tap.") {
            VStack(spacing: 18) {
                RoundedRectangle(cornerRadius: radii[shapeIndex], style: .continuous)
                    .fill(theme.accentColor.opacity(0.85))
                    .frame(width: 108, height: 108)
                    .overlay(
                        Text("Tap")
                            .font(.app(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    )
                    .animation(.spring(response: 0.5, dampingFraction: 0.62), value: shapeIndex)
                    .onTapGesture {
                        shapeIndex = (shapeIndex + 1) % radii.count
                    }

                HStack(spacing: 8) {
                    ForEach(0..<3) { index in
                        Button {
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                                selected = index
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: icons[index])
                                    .font(.system(size: 13, weight: .semibold))
                                Text(labels[index])
                                    .font(.app(size: 12, weight: .medium))
                            }
                            .foregroundStyle(selected == index ? theme.accentColor : theme.textSecondary)
                            .frame(width: selected == index ? 112 : 84, height: 42)
                            .background(
                                Capsule()
                                    .fill(selected == index ? theme.accentColor.opacity(0.16) : Color(uiColor: .tertiarySystemFill))
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(selected == index ? theme.accentColor.opacity(0.4) : Color.clear, lineWidth: 0.5)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    showSheet = true
                } label: {
                    Text("Open bottom sheet")
                        .font(.app(size: 13, weight: .medium))
                        .foregroundStyle(theme.accentColor)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .sheet(isPresented: $showSheet) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("New task")
                        .font(.app(size: 20, weight: .semibold))
                    Text("Drag the handle or swipe down. Detents and interruption are handled by the system.")
                        .font(.app(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .presentationDetents([.height(220), .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
        }
    }
}

private struct ZoomTransitionDemo: View {
    @Namespace private var ns
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        LabCard(index: "05", title: "Cross-screen zoom", subtitle: "iOS 18 zoom transition. The card is the source, the pushed page is the destination, and the back swipe stays interactive.") {
            NavigationLink {
                ZoomDetailPage()
                    .materialZoomDestination(id: "zoom-card", in: ns)
            } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.accentColor.opacity(0.85))
                        .frame(width: 52, height: 52)
                        .overlay(
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Open detail")
                            .font(.app(size: 15, weight: .medium))
                            .foregroundStyle(theme.textPrimary)
                        Text("Zoom from this card")
                            .font(.app(size: 12))
                            .foregroundStyle(theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.textTertiary)
                }
                .padding(12)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .materialZoomSource(id: "zoom-card", in: ns)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct ZoomDetailPage: View {
    @EnvironmentObject private var theme: ThemeManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RoundedRectangle(cornerRadius: 0, style: .continuous)
                    .fill(theme.accentColor.opacity(0.85))
                    .frame(height: 220)
                    .overlay(
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    )
                VStack(alignment: .leading, spacing: 8) {
                    Text("Zoom detail")
                        .font(.app(size: 24, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text("The system owns the morph, the back gesture and interruption. On iOS 17 the same link falls back to a plain push.")
                        .font(.app(size: 13))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 30)
        }
        .navigationTitle("Detail")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PredictiveBackDemo: View {
    @State private var progress: CGFloat = 0
    @State private var settled = false
    @EnvironmentObject private var theme: ThemeManager

    private let travel: CGFloat = 260

    var body: some View {
        LabCard(index: "06", title: "Predictive back", subtitle: "Drag from the left edge. Every frame follows your finger, and releasing early cancels mid-flight.") {
            VStack(spacing: 10) {
                ZStack {
                    previousPage
                        .scaleEffect(0.94 + 0.06 * progress)
                        .opacity(0.5 + 0.5 * progress)

                    currentPage
                        .clipShape(RoundedRectangle(cornerRadius: 22 * progress, style: .continuous))
                        .scaleEffect(1 - 0.08 * progress, anchor: .leading)
                        .offset(x: travel * progress)
                        .shadow(color: .black.opacity(0.28 * progress), radius: 20 * progress, x: -10 * progress, y: 0)
                        .overlay(alignment: .topLeading) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(12)
                                .opacity(Double(progress))
                        }
                }
                .frame(height: 300)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(alignment: .leading) {
                    if progress == 0 && !settled {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(theme.textTertiary)
                            .padding(.leading, 8)
                    }
                }
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.clear)
                        .frame(width: 44)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    guard !settled else { return }
                                    progress = min(max(value.translation.width / travel, 0), 1)
                                }
                                .onEnded { value in
                                    guard !settled else { return }
                                    if progress > 0.32 || value.predictedEndTranslation.width > travel * 1.4 {
                                        withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) {
                                            progress = 1
                                            settled = true
                                        }
                                    } else {
                                        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                                            progress = 0
                                        }
                                    }
                                }
                        )
                }

                HStack {
                    Text(settled ? "Committed" : "Drag from the left edge")
                        .font(.app(size: 11))
                        .foregroundStyle(theme.textTertiary)
                    Spacer()
                    if settled {
                        Button {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                                progress = 0
                                settled = false
                            }
                        } label: {
                            Text("Reopen")
                                .font(.app(size: 12, weight: .medium))
                                .foregroundStyle(theme.accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var currentPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            theme.accentColor.opacity(0.85)
                .frame(height: 78)
                .overlay(alignment: .bottomLeading) {
                    Text("Detail")
                        .font(.app(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(14)
                }

            VStack(alignment: .leading, spacing: 10) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 200, height: 9)
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 160, height: 9)
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 180, height: 9)
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 120, height: 9)
            }
            .padding(16)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }

    private var previousPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Inbox")
                .font(.app(size: 20, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 12)

            VStack(spacing: 10) {
                ForEach(0..<3) { _ in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(theme.accentColor.opacity(0.18))
                            .frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: 4) {
                            Capsule().fill(Color.primary.opacity(0.14)).frame(width: 110, height: 7)
                            Capsule().fill(Color.primary.opacity(0.08)).frame(width: 150, height: 6)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }
}

private struct MotionTokensDemo: View {
    private struct Curve: Identifiable {
        let id: Int
        let name: String
        let use: String
        let c1: Double
        let c2: Double
        let c3: Double
        let c4: Double
        let duration: Double
    }

    @State private var selected = 0
    @State private var playing = false
    @EnvironmentObject private var theme: ThemeManager

    private let curves: [Curve] = [
        Curve(id: 0, name: "Standard", use: "General movement", c1: 0.2, c2: 0, c3: 0, c4: 1, duration: 0.3),
        Curve(id: 1, name: "Decelerate", use: "Entering the screen", c1: 0.05, c2: 0.7, c3: 0.1, c4: 1, duration: 0.35),
        Curve(id: 2, name: "Accelerate", use: "Leaving the screen", c1: 0.3, c2: 0, c3: 0.8, c4: 0.15, duration: 0.25),
        Curve(id: 3, name: "Linear", use: "Progress and rotation", c1: 0, c2: 0, c3: 1, c4: 1, duration: 0.4)
    ]

    var body: some View {
        LabCard(index: "07", title: "Motion tokens", subtitle: "Duration and easing are tokens, not per-component numbers. Tap a curve to feel the difference.") {
            VStack(spacing: 14) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 4)
                            .padding(.horizontal, 6)
                        Circle()
                            .fill(theme.accentColor)
                            .frame(width: 20, height: 20)
                            .offset(x: playing ? max(0, geo.size.width - 20) : 0)
                            .animation(
                                .timingCurve(
                                    curves[selected].c1,
                                    curves[selected].c2,
                                    curves[selected].c3,
                                    curves[selected].c4,
                                    duration: curves[selected].duration
                                ),
                                value: playing
                            )
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 40)

                HStack(spacing: 8) {
                    ForEach(curves) { curve in
                        Button {
                            selected = curve.id
                            playing = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                playing = true
                            }
                        } label: {
                            VStack(spacing: 6) {
                                curveShape(curve)
                                    .frame(height: 52)
                                Text(curve.name)
                                    .font(.app(size: 10, weight: .medium))
                                    .foregroundStyle(selected == curve.id ? theme.accentColor : theme.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selected == curve.id ? theme.accentColor.opacity(0.12) : Color(uiColor: .tertiarySystemGroupedBackground))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Text(curves[selected].use)
                        .font(.app(size: 11))
                        .foregroundStyle(theme.textTertiary)
                    Spacer()
                    Text("\(Int(curves[selected].duration * 1000))ms")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.textSecondary)
                }
            }
        }
    }

    private func curveShape(_ curve: Curve) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                path.move(to: CGPoint(x: 0, y: h))
                for index in 0...40 {
                    let t = Double(index) / 40
                    let x = 3 * pow(1 - t, 2) * t * curve.c1 + 3 * (1 - t) * t * t * curve.c3 + pow(t, 3)
                    let y = 3 * pow(1 - t, 2) * t * curve.c2 + 3 * (1 - t) * t * t * curve.c4 + pow(t, 3)
                    path.addLine(to: CGPoint(x: CGFloat(x) * w, y: h - CGFloat(y) * h))
                }
            }
            .stroke(
                selected == curve.id ? theme.accentColor : theme.textSecondary,
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )
        }
    }
}
