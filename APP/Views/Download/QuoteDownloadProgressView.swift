import SwiftUI

struct QuoteDownloadProgressView: View {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let metrics: DownloadMetrics
    let status: DownloadStatus
    let error: String?
    let accentColor: Color
    let samples: [DownloadRuntime.SpeedSample]
    var onOpenDetails: () -> Void = {}
    var onDiagnostics: (() -> Void)? = nil

    @State private var iconPulse = false
    @State private var celebrated = false

    private var color: Color {
        switch status {
        case .waiting, .paused: return .orange
        case .downloading, .completed: return accentColor
        case .failed: return .red
        case .cancelled: return .gray
        }
    }

    private var statusText: String {
        switch status {
        case .waiting: return "download_waiting".localized
        case .downloading: return "downloading".localized
        case .paused: return "download_paused".localized
        case .completed: return "download_completed".localized
        case .failed: return "download_failed".localized
        case .cancelled: return "download_cancelled".localized
        }
    }

    private var statusIcon: String {
        switch status {
        case .waiting: return "clock.fill"
        case .downloading: return "arrow.down.circle.fill"
        case .paused: return "pause.circle.fill"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .cancelled: return "slash.circle.fill"
        }
    }

    private var isLive: Bool {
        status == .downloading
    }

    private var headline: String {
        if status == .completed, metrics.totalBytes > 0 {
            return TransferFormat.bytes(metrics.totalBytes)
        }
        guard headlineSpeed >= 1 else { return "--" }
        return TransferFormat.speed(headlineSpeed)
    }

    private var headlineSpeed: Double {
        if isLive, metrics.instantSpeed > 0 { return metrics.instantSpeed }
        if let last = samples.last, last.speed > 0 { return last.speed }
        return max(0, metrics.instantSpeed)
    }

    private var percentText: String {
        if status == .completed { return "100%" }
        guard metrics.totalBytes > 0 else { return "--" }
        let value = Int(floor(max(0, min(1, metrics.progress)) * 100))
        return "\(value)%"
    }

    private var trendSymbol: String? {
        guard isLive else { return nil }
        switch metrics.trend {
        case 1: return "arrow.up.right"
        case -1: return "arrow.down.right"
        default: return nil
        }
    }

    private var trendColor: Color {
        metrics.trend > 0
            ? Color(red: 0.24, green: 0.78, blue: 0.52)
            : Color(red: 0.96, green: 0.42, blue: 0.40)
    }

    private var footerTrailing: String {
        switch status {
        case .downloading:
            if metrics.remainingTime > 1 {
                return String(format: "quote_eta".localized,
                              TransferFormat.duration(metrics.remainingTime))
            }
            return metrics.elapsed > 1 ? TransferFormat.clock(metrics.elapsed) : ""
        case .completed:
            guard metrics.averageSpeed > 1 else { return "" }
            return "\(TransferFormat.speed(metrics.averageSpeed)) · \(TransferFormat.clock(metrics.elapsed))"
        case .paused:
            return metrics.elapsed > 1 ? TransferFormat.clock(metrics.elapsed) : ""
        case .failed, .cancelled:
            return ""
        case .waiting:
            return ""
        }
    }

    private var progressLabels: some View {
        HStack(spacing: 4) {
            Text(TransferFormat.bytes(metrics.completedBytes))
            Text("/")
                .foregroundStyle(themeManager.textTertiary)
            Text(metrics.totalBytes > 0 ? TransferFormat.bytes(metrics.totalBytes) : "--")
            Spacer(minLength: 0)
        }
        .font(.system(size: 9, weight: .medium, design: .monospaced))
        .foregroundStyle(themeManager.textSecondary)
        .lineLimit(1)
        .padding(.leading, 32)
        .padding(.trailing, 5)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header

            QuoteCurveChart(
                samples: samples,
                metrics: metrics,
                status: status,
                color: color
            )

            progressLabels

            footer

            if let error, !error.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.app(size: 10))
                        .foregroundStyle(.red)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .animation(.easeInOut(duration: 0.16), value: status)
        .onChange(of: status) { old, new in
            guard old != new else { return }
            // 状态图标弹跳
            guard !reduceMotion else { return }
            iconPulse = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { iconPulse = false }
            // 下载完成：绿波横扫全屏 + 通知（动画与全局系统真正关联起来）
            if new == .completed {
                SweepCenter.shared.sweep(
                    from: .center,
                    colors: GlassActionButton.greenWave,
                    work: {},
                    change: {}
                )
                ToastCenter.shared.show(
                    "download_completed".localized,
                    description: metrics.totalBytes > 0 ? TransferFormat.bytes(metrics.totalBytes) : nil,
                    icon: "checkmark.circle.fill",
                    tint: .green
                )
            }
        }
    }


    private var header: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: statusIcon)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(color)
                        .scaleEffect(iconPulse ? 1.35 : 1)
                        .animation(.spring(response: 0.3, dampingFraction: 0.55), value: iconPulse)
                    StaggeredLabel(text: statusText, font: .app(size: 10.5, weight: .medium))
                        .foregroundStyle(themeManager.textSecondary)
                        .lineLimit(1)
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    drums(for: headline, fontSize: 20, color: color, weight: .bold)
                        .lineLimit(1)
                    if let trendSymbol {
                        Image(systemName: trendSymbol)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(trendColor)
                    }
                }
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 1) {
                drums(for: percentText, fontSize: 20, color: color, weight: .bold)
            }
        }
    }

    /// 数字位鼓轮滚动、其余字符静止（"2.4 MB/s"、"42%"、"100%"）
    private func drums(for text: String, fontSize: CGFloat, color: Color, weight: Font.Weight) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: weight, design: .monospaced))
            .foregroundStyle(color)
            .fixedSize()
            .accessibilityLabel(text)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            // 详情/关于脱壳：共享一块玻璃体，点一下词滑入、再点执行
            GlassButtonGroup(
                actions: detailActions,
                material: .clear
            ) { groupAction in
                groupAction.action?()
            }
            Spacer(minLength: 4)

            if !footerTrailing.isEmpty {
                Text(footerTrailing)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private var detailActions: [GlassGroupAction] {
        var list: [GlassGroupAction] = [
            GlassGroupAction(id: "detail", icon: "info.circle", reveal: "detail_action".localized) {
                SoundEffects.play(.pop)
                onOpenDetails()
            }
        ]
        if status == .completed, let onDiagnostics {
            list.append(
                GlassGroupAction(id: "diagnostics", icon: "questionmark.circle", reveal: "关于脱壳") {
                    SoundEffects.play(.tap)
                    onDiagnostics()
                }
            )
        }
        return list
    }
}


private struct QuoteCurveChart: View {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.isFastScrolling) private var isFastScrolling
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let samples: [DownloadRuntime.SpeedSample]
    let metrics: DownloadMetrics
    let status: DownloadStatus
    let color: Color

    @State private var revealStart: Date?
    @State private var isRevealing = false
    @State private var didReveal = false

    private let chartHeight: CGFloat = 128
    private let leftInset: CGFloat = 32
    private let rightInset: CGFloat = 5
    private let topInset: CGFloat = 7
    private let bottomInset: CGFloat = 15
    private let revealDuration: TimeInterval = 1.05

    private var averageColor: Color {
        themeManager.isDarkMode
            ? Color(red: 0.93, green: 0.80, blue: 0.42)
            : Color(red: 0.66, green: 0.50, blue: 0.08)
    }

    private var areaColors: [Color] {
        themeManager.isDarkMode
            ? [color.opacity(0.42), color.opacity(0.055)]
            : [color.opacity(0.24), color.opacity(0.02)]
    }

    private var denominator: Double {
        if metrics.totalBytes > 0 { return Double(metrics.totalBytes) }
        return Double(max(metrics.completedBytes, samples.last?.bytes ?? 0, 1))
    }

    var body: some View {
        GeometryReader { geometry in
            let plot = CGRect(
                x: leftInset,
                y: topInset,
                width: max(1, geometry.size.width - leftInset - rightInset),
                height: max(1, geometry.size.height - topInset - bottomInset)
            )
            let range = axisRange()
            let points = makePoints(plot: plot, range: range)
            let ticks = tickValues(range)
            let averageY = metrics.averageSpeed > 1
                ? position(metrics.averageSpeed, plot: plot, range: range)
                : nil

            ZStack(alignment: .topLeading) {
                if points.count >= 2 {
            QuoteGridCanvas(
                plot: plot,
                ticks: ticks,
                range: range,
                averageY: averageY,
                averageColor: averageColor,
                progress: metrics.progress,
                progressColor: color
            )

                    TimelineView(
                        .animation(minimumInterval: 1.0 / 60.0, paused: !isRevealing)
                    ) { timeline in
                        let reveal = revealValue(at: timeline.date)

                        ZStack(alignment: .topLeading) {
                            QuoteAreaShape(points: points, baseline: plot.maxY, reveal: reveal)
                                .fill(
                                    LinearGradient(
                                        colors: areaColors,
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )

                            QuoteCurveShape(points: points, reveal: reveal)
                                .stroke(
                                    color,
                                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                                )
                                .shadow(color: color.opacity(0.35), radius: 1.6, x: 0, y: 0)

                            headDot(at: points.last, reveal: reveal)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .allowsHitTesting(false)

                    if let averageY {
                        averageTag(plot: plot, y: averageY)
                    }
                } else {
                    QuoteIdleCanvas(plot: plot, status: status, color: color)
                }
            }
        }
        .frame(height: chartHeight)
        .onAppear(perform: startReveal)
        .glassOnChange(of: isFastScrolling) { fast in
            guard fast, isRevealing else { return }
            isRevealing = false
        }
    }

    private func revealValue(at date: Date) -> CGFloat {
        guard isRevealing, let start = revealStart else { return 1 }
        let elapsed = max(0, date.timeIntervalSince(start))
        let progress = min(1, elapsed / revealDuration)
        return CGFloat(1 - pow(1 - progress, 3))
    }

    private func startReveal() {
        guard !didReveal else { return }
        didReveal = true
        guard !reduceMotion, !isFastScrolling else { return }

        revealStart = Date()
        isRevealing = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64((revealDuration + 0.08) * 1_000_000_000))
            isRevealing = false
        }
    }

    @ViewBuilder
    private func headDot(at point: CGPoint?, reveal: CGFloat) -> some View {
        if let point {
            let opacity = min(1, max(0, (reveal - 0.9) / 0.1))
            ZStack {
                Circle()
                    .fill(color.opacity(0.20))
                    .frame(width: 14, height: 14)
                Circle()
                    .fill(color)
                    .frame(width: 5.5, height: 5.5)
                Circle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 1.8, height: 1.8)
            }
            .frame(width: 14, height: 14)
            .offset(x: point.x - 7, y: point.y - 7)
            .opacity(opacity)
            .allowsHitTesting(false)
        }
    }

    private func averageTag(plot: CGRect, y: CGFloat) -> some View {
        let label = String(format: "quote_avg_tag".localized,
                           TransferFormat.speed(metrics.averageSpeed))
        return HStack(spacing: 3) {
            Circle()
                .fill(averageColor)
                .frame(width: 2.5, height: 2.5)
            Text(label)
                .font(.system(size: 6.2, weight: .semibold, design: .monospaced))
                .foregroundStyle(averageColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 3.5)
        .padding(.vertical, 1.2)
        .background(Capsule().fill(themeManager.backgroundPrimary.opacity(0.62)))
        .offset(
            x: plot.minX + 1,
            y: min(max(y - 6.5, plot.minY + 1), plot.maxY - 13)
        )
        .allowsHitTesting(false)
    }


    private func axisRange() -> QuoteAxisRange {
        var maxSpeed = max(0, metrics.instantSpeed)
        var minSpeed = maxSpeed
        for sample in samples {
            let speed = max(0, sample.speed)
            if speed > maxSpeed { maxSpeed = speed }
            if speed < minSpeed { minSpeed = speed }
        }
        let average = max(0, metrics.averageSpeed)
        let peak = max(0, metrics.peakSpeed)
        if average > maxSpeed { maxSpeed = average }
        if peak > maxSpeed { maxSpeed = peak }
        if average < minSpeed { minSpeed = average }
        if peak < minSpeed { minSpeed = peak }
        let span = max(maxSpeed - minSpeed, maxSpeed * 0.25, 1)
        let step = Self.niceStep(span / 4)
        let lower = floor(max(0, minSpeed - span * 0.12) / step) * step
        var upper = ceil((maxSpeed + span * 0.12) / step) * step
        if upper <= lower { upper = lower + step * 4 }
        while (upper - lower) / step < 4 { upper += step }
        return QuoteAxisRange(lower: lower, upper: upper, step: step)
    }

    private func tickValues(_ range: QuoteAxisRange) -> [Double] {
        var values: [Double] = []
        var value = range.lower
        while value <= range.upper + range.step * 0.001 && values.count < 8 {
            values.append(value)
            value += range.step
        }
        return values
    }

    private func makePoints(plot: CGRect, range: QuoteAxisRange) -> [CGPoint] {
        guard samples.count >= 2 else { return [] }

        let limit = 900
        let stride = max(1, Int(ceil(Double(samples.count) / Double(limit))))
        var picked: [DownloadRuntime.SpeedSample] = []
        var index = 0
        while index < samples.count {
            picked.append(samples[index])
            index += stride
        }
        if let last = samples.last,
           (picked.last?.bytes != last.bytes) || (picked.last?.time != last.time) {
            picked.append(last)
        }

        if status == .downloading,
           let last = picked.last,
           metrics.completedBytes > last.bytes {
            picked.append(DownloadRuntime.SpeedSample(
                time: Date().timeIntervalSince1970,
                bytes: metrics.completedBytes,
                speed: max(0, metrics.instantSpeed),
                elapsed: metrics.elapsed
            ))
        }

        return picked.map { sample in
            let ratio = min(1, max(0, Double(sample.bytes) / denominator))
            return CGPoint(
                x: plot.minX + plot.width * CGFloat(ratio),
                y: position(max(0, sample.speed), plot: plot, range: range)
            )
        }
    }

    private func position(_ value: Double, plot: CGRect, range: QuoteAxisRange) -> CGFloat {
        let span = max(range.upper - range.lower, 1)
        let ratio = min(1, max(0, (value - range.lower) / span))
        return plot.maxY - plot.height * CGFloat(ratio)
    }

    private static func niceStep(_ value: Double) -> Double {
        let exponent = floor(log10(max(value, 1)))
        let base = pow(10, exponent)
        let normalized = value / base
        let nice: Double
        if normalized <= 1 {
            nice = 1
        } else if normalized <= 2 {
            nice = 2
        } else if normalized <= 5 {
            nice = 5
        } else {
            nice = 10
        }
        return nice * base
    }
}


private struct QuoteAxisRange {
    var lower: Double
    var upper: Double
    var step: Double
}

private struct QuoteGridCanvas: View {
    @Environment(ThemeManager.self) private var themeManager

    let plot: CGRect
    let ticks: [Double]
    let range: QuoteAxisRange
    let averageY: CGFloat?
    let averageColor: Color
    let progress: Double
    let progressColor: Color
    private let labelFont = Font.system(size: 6.5, weight: .medium, design: .monospaced)

    var body: some View {
        Canvas { context, _ in
            var grid = Path()
            for tick in ticks {
                let y = position(tick)
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            }
            context.stroke(grid, with: .color(themeManager.subtleFill(0.075)), lineWidth: 0.5)

            for tick in ticks {
                let y = position(tick)
                guard y < plot.maxY - 1 else { continue }
                let label = Text(TransferFormat.speedCompact(tick))
                    .font(labelFont)
                    .foregroundColor(themeManager.textSecondary)
                context.draw(label, at: CGPoint(x: plot.minX - 4, y: y),
                             anchor: UnitPoint(x: 1, y: 0.5))
            }

            if let averageY {
                var dashed = Path()
                dashed.move(to: CGPoint(x: plot.minX, y: averageY))
                dashed.addLine(to: CGPoint(x: plot.maxX, y: averageY))
                context.stroke(
                    dashed,
                    with: .color(averageColor.opacity(0.5)),
                    style: StrokeStyle(lineWidth: 0.9, dash: [3, 2.5])
                )
            }

            let barHeight: CGFloat = 4
            let barY = plot.maxY + 4
            let track = CGRect(x: plot.minX, y: barY, width: plot.width, height: barHeight)
            context.fill(
                Path(roundedRect: track, cornerRadius: barHeight / 2),
                with: .color(themeManager.subtleFill(0.10))
            )
            let clamped = max(0, min(1, progress))
            if clamped > 0 {
                let fill = CGRect(
                    x: plot.minX,
                    y: barY,
                    width: plot.width * clamped,
                    height: barHeight
                )
                context.fill(
                    Path(roundedRect: fill, cornerRadius: barHeight / 2),
                    with: .color(progressColor)
                )
            }
        }
        .allowsHitTesting(false)
    }

    private func position(_ value: Double) -> CGFloat {
        let span = max(range.upper - range.lower, 1)
        let ratio = min(1, max(0, (value - range.lower) / span))
        return plot.maxY - plot.height * CGFloat(ratio)
    }
}

private struct QuoteIdleCanvas: View {
    @Environment(ThemeManager.self) private var themeManager

    let plot: CGRect
    let status: DownloadStatus
    let color: Color

    var body: some View {
        Canvas { context, _ in
            var line = Path()
            let y = plot.midY
            line.move(to: CGPoint(x: plot.minX, y: y))
            line.addLine(to: CGPoint(x: plot.maxX, y: y))
            context.stroke(
                line,
                with: .color(color.opacity(0.22)),
                style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3, 3])
            )

            guard status == .waiting else { return }
            let label = Text("download_waiting_sample".localized)
                .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                .foregroundColor(themeManager.textSecondary)
            context.draw(label, at: CGPoint(x: plot.midX, y: plot.midY - 12), anchor: .center)
        }
        .allowsHitTesting(false)
    }
}


private struct QuoteCurveShape: Shape {
    var points: [CGPoint]
    var reveal: CGFloat

    var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let trimmed = Self.trimmed(points, reveal: reveal)
        guard let first = trimmed.first else { return path }
        path.move(to: first)
        for point in trimmed.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }

    static func trimmed(_ points: [CGPoint], reveal: CGFloat) -> [CGPoint] {
        guard points.count > 1 else { return points }
        let clamped = min(1, max(0, reveal))
        if clamped >= 0.999 { return points }
        guard let first = points.first, let last = points.last else { return [] }

        let cut = first.x + (last.x - first.x) * clamped
        var result: [CGPoint] = []
        result.reserveCapacity(points.count)
        for point in points {
            if point.x <= cut {
                result.append(point)
            } else {
                if let previous = result.last, point.x > previous.x {
                    let t = (cut - previous.x) / (point.x - previous.x)
                    result.append(CGPoint(
                        x: cut,
                        y: previous.y + (point.y - previous.y) * t
                    ))
                }
                break
            }
        }
        return result
    }
}

private struct QuoteAreaShape: Shape {
    var points: [CGPoint]
    var baseline: CGFloat
    var reveal: CGFloat

    var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let trimmed = QuoteCurveShape.trimmed(points, reveal: reveal)
        guard let first = trimmed.first, let last = trimmed.last else { return path }
        path.move(to: CGPoint(x: first.x, y: baseline))
        path.addLine(to: first)
        for point in trimmed.dropFirst() {
            path.addLine(to: point)
        }
        path.addLine(to: CGPoint(x: last.x, y: baseline))
        path.closeSubpath()
        return path
    }
}
