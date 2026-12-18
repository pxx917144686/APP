import SwiftUI

struct KLineDownloadProgressView: View {
    @Environment(ThemeManager.self) private var themeManager
    let metrics: DownloadMetrics
    let status: DownloadStatus
    let error: String?
    let accentColor: Color
    let samples: [DownloadRuntime.SpeedSample]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrated = false
    @State private var sweepLeading: CGFloat = -0.6
    @State private var iconPulse = false

    private var progress: Double {
        guard metrics.totalBytes > 0 else { return 0 }
        return max(0, min(1, metrics.progress))
    }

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

    private var sizeText: String {
        let completed = TransferFormat.bytes(metrics.completedBytes)
        guard metrics.totalBytes > 0, status != .completed else { return completed }
        return "\(completed) / \(TransferFormat.bytes(metrics.totalBytes))"
    }

    private var progressText: String {
        guard metrics.totalBytes > 0 else { return "--" }
        return "\(Int(floor(progress * 100)))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: statusIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                    .scaleEffect(iconPulse ? 1.3 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.55), value: iconPulse)
                StaggeredLabel(text: statusText, font: .app(size: 11.5, weight: .medium))
                    .foregroundStyle(themeManager.textSecondary)
                Spacer(minLength: 4)
                if status == .downloading {
                    speedDrums
                }
                progressDrums
            }

            progressBar

            HeartbeatTracePanel(
                samples: samples,
                metrics: metrics,
                status: status,
                color: color,
                isLive: status == .downloading
            )
            .frame(height: 128)

            HStack(spacing: 8) {
                Text(sizeText)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if status == .completed {
                    Text("\(TransferFormat.speed(metrics.averageSpeed)) · \(TransferFormat.clock(metrics.elapsed))")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                } else if status == .failed || status == .cancelled {
                    Text(TransferFormat.clock(metrics.elapsed))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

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
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: status)
        .overlay {
            if celebrated {
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, color.opacity(0.4), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.55)
                    .offset(x: sweepLeading * geo.size.width)
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: status) { _, new in
            guard new == .completed else { return }
            guard !reduceMotion else { return }
            iconPulse = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { iconPulse = false }
            celebrated = true
            sweepLeading = -0.6
            withAnimation(.easeOut(duration: 0.75)) {
                sweepLeading = 1.25
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                celebrated = false
            }
        }
    }


    private var progressBar: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(themeManager.fillPrimary.opacity(0.55))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.7), color],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(width * progress, progress > 0.001 ? 4 : 0))
                if status == .downloading, progress > 0.005 {
                    Circle()
                        .fill(Color.white.opacity(0.95))
                        .frame(width: 4, height: 4)
                        .shadow(color: color.opacity(0.85), radius: 3)
                        .offset(x: max(width * progress - 2, 2))
                }
            }
        }
        .frame(height: 5)
        .animation(.spring(response: 0.55, dampingFraction: 0.9), value: progress)
        .animation(.easeOut(duration: 0.25), value: status)
    }


    private func drums(
        for text: String,
        fontSize: CGFloat,
        color: Color
    ) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, char in
                if char.isNumber, let digit = char.wholeNumberValue {
                    DrumDigit(
                        digit: digit,
                        fontSize: fontSize,
                        weight: .bold,
                        color: color,
                        reduceMotion: reduceMotion,
                        design: .monospaced
                    )
                } else {
                    Text(String(char))
                        .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                        .foregroundStyle(color)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private var progressDrums: some View {
        drums(for: progressText, fontSize: 12.5, color: color)
    }

    private var speedDrums: some View {
        drums(for: TransferFormat.speed(metrics.instantSpeed), fontSize: 10.5, color: themeManager.textSecondary.opacity(0.85))
            .padding(.trailing, 6)
    }
}

private struct HeartbeatTracePanel: View {
    let samples: [DownloadRuntime.SpeedSample]
    let metrics: DownloadMetrics
    let status: DownloadStatus
    let color: Color
    let isLive: Bool

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.isFastScrolling) private var isFastScrolling

    private let maxPoints = 900
    private let leftInset: CGFloat = 30
    private let rightInset: CGFloat = 6
    private let topInset: CGFloat = 23
    private let bottomInset: CGFloat = 15

    @State private var isStale = false

    private var staleKey: String {
        "\(samples.last?.time ?? 0)|\(isLive)"
    }

    private var denominator: Double {
        if metrics.totalBytes > 0 { return Double(metrics.totalBytes) }
        return Double(max(metrics.completedBytes, samples.last?.bytes ?? 0, 1))
    }

    private var lastFraction: Double {
        max(0, min(1, Double(metrics.completedBytes) / denominator))
    }

    private var peakFraction: Double {
        guard let first = samples.first else { return 0 }
        let target = metrics.peakSpeed
        var best = first
        var bestDiff = abs(first.speed - target)
        for sample in samples {
            let diff = abs(sample.speed - target)
            if diff < bestDiff {
                bestDiff = diff
                best = sample
            }
        }
        return max(0, min(1, Double(best.bytes) / denominator))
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
            let fractions = xFractions(width: plot.width)
            let labels = fractions.map { elapsedLabel(at: $0) }

            ZStack {
                if points.count >= 2 {
                    Canvas { context, _ in
                        drawAxes(&context, plot: plot, range: range, hasCurve: true, fractions: fractions, labels: labels)
                        drawAverageLine(&context, plot: plot, range: range)
                        drawPeak(&context, plot: plot, range: range)
                    }
                    .allowsHitTesting(false)
                }

                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isLive || isStale || isFastScrolling)) { timeline in
                    Canvas { context, _ in
                        let hasData = points.count >= 2

                        guard hasData else {
                            drawAxes(&context, plot: plot, range: range, hasCurve: false, fractions: [], labels: [])
                            drawIdle(&context, plot: plot)
                            drawHUD(&context, plot: plot, hasData: false)
                            return
                        }

                        drawArea(&context, plot: plot, points: points)
                        drawTrace(&context, points: points)
                        drawNodes(&context, points: points)
                        drawHead(&context, plot: plot, points: points,
                                 pulse: Self.pulsePhase(at: timeline.date),
                                 pulsing: isLive && !isStale)
                        drawHUD(&context, plot: plot, hasData: true)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
        .task(id: staleKey) {
            isStale = false
            guard isLive else { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            isStale = true
        }
    }

    private static func pulsePhase(at date: Date) -> Double {
        let seconds = date.timeIntervalSinceReferenceDate
        return seconds.truncatingRemainder(dividingBy: 1.1) / 1.1
    }

    private func sampleElapsed(_ sample: DownloadRuntime.SpeedSample) -> TimeInterval {
        if let elapsed = sample.elapsed { return max(0, elapsed) }
        return max(0, sample.time - (samples.first?.time ?? sample.time))
    }

    private func axisRange() -> (lower: Double, upper: Double, step: Double) {
        var speeds = samples.map { max(0, $0.speed) }
        speeds.append(max(0, metrics.instantSpeed))
        speeds.append(max(0, metrics.averageSpeed))
        speeds.append(max(0, metrics.peakSpeed))
        guard let maxSpeed = speeds.max(), let minSpeed = speeds.min() else {
            return (0, 1_048_576, 262_144)
        }
        let rawSpan = max(maxSpeed - minSpeed, maxSpeed * 0.12, 1)
        let step = niceStep(rawSpan / 5)
        let lower = floor(max(0, minSpeed - rawSpan * 0.15) / step) * step
        let upper = max(ceil((maxSpeed + rawSpan * 0.15) / step) * step, lower + step * 4)
        return (lower, upper, step)
    }

    private func niceStep(_ value: Double) -> Double {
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

    private func makePoints(plot: CGRect, range: (lower: Double, upper: Double, step: Double)) -> [CGPoint] {
        guard samples.count >= 2 else { return [] }
        let step = max(1, samples.count / maxPoints)
        var picked: [DownloadRuntime.SpeedSample] = []
        var index = 0
        while index < samples.count {
            picked.append(samples[index])
            index += step
        }
        if let last = samples.last, picked.last?.bytes != last.bytes {
            picked.append(last)
        }

        var points = picked.map { sample in
            let fraction = max(0, min(1, Double(sample.bytes) / denominator))
            let x = plot.minX + plot.width * CGFloat(fraction)
            let ratio = CGFloat(max(0, min(1, (max(0, sample.speed) - range.lower) / (range.upper - range.lower))))
            let y = plot.maxY - plot.height * ratio
            return CGPoint(x: x, y: y)
        }

        if status == .downloading, metrics.instantSpeed > 1 {
            let fraction = max(0, min(1, Double(metrics.completedBytes) / denominator))
            let ratio = CGFloat(max(0, min(1, (metrics.instantSpeed - range.lower) / (range.upper - range.lower))))
            let current = CGPoint(x: plot.minX + plot.width * CGFloat(fraction),
                                  y: plot.maxY - plot.height * ratio)
            if let last = points.last,
               abs(last.x - current.x) < 0.5,
               abs(last.y - current.y) < 0.5 {
                points[points.count - 1] = current
            } else {
                points.append(current)
            }
        }

        return points
    }

    private func xFractions(width: CGFloat) -> [Double] {
        if width < 280 { return [0, 1.0 / 3.0, 2.0 / 3.0, 1] }
        return [0, 0.25, 0.5, 0.75, 1]
    }

    private func drawHUD(_ context: inout GraphicsContext, plot: CGRect, hasData: Bool) {
        let title: Text
        if hasData {
            title = Text("kline_hud_title".localized(hudSpeed(metrics.averageSpeed), hudSpeed(metrics.peakSpeed)))
                .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                .foregroundColor(themeManager.textSecondary)
        } else {
            title = Text(status == .paused ? "download_paused".localized : "download_waiting_sample".localized)
                .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                .foregroundColor(themeManager.textSecondary)
        }
        context.draw(title, at: CGPoint(x: plot.minX, y: 2), anchor: .topLeading)

        let detail: Text
        if hasData, status != .completed {
            let remaining = metrics.totalBytes > 0 ? TransferFormat.bytes(metrics.remainingBytes) : "--"
            detail = Text(String(format: "chart_hud_detail".localized,
                                 remaining,
                                 TransferFormat.clock(metrics.elapsed)))
                .font(.system(size: 6.5, weight: .medium, design: .monospaced))
                .foregroundColor(.secondary.opacity(0.75))
        } else {
            detail = Text(" ")
                .font(.app(size: 6.5))
        }
        context.draw(detail, at: CGPoint(x: plot.minX, y: 12), anchor: .topLeading)

        guard hasData else { return }

        let arrow: String
        let arrowColor: Color
        switch metrics.trend {
        case 1:
            arrow = "↑"
            arrowColor = Color(red: 0.20, green: 0.72, blue: 0.45)
        case -1:
            arrow = "↓"
            arrowColor = Color(red: 0.92, green: 0.35, blue: 0.35)
        default:
            arrow = "→"
            arrowColor = Color.secondary
        }
        let arrowText = Text(arrow)
            .font(.app(size: 9, weight: .bold))
            .foregroundColor(arrowColor)
        context.draw(arrowText, at: CGPoint(x: plot.maxX, y: 1), anchor: .topTrailing)
    }

    private func hudSpeed(_ value: Double) -> String {
        value > 1 ? TransferFormat.speed(value) : "--"
    }

    private func drawAxes(_ context: inout GraphicsContext, plot: CGRect,
                          range: (lower: Double, upper: Double, step: Double),
                          hasCurve: Bool, fractions: [Double], labels: [String]) {
        var axes = Path()
        axes.move(to: CGPoint(x: plot.minX, y: plot.minY))
        axes.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        axes.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        context.stroke(axes, with: .color(themeManager.hairline(0.20)), lineWidth: 0.7)

        var grid = Path()
        var value = range.lower
        var count = 0
        while value <= range.upper + range.step * 0.001 && count < 7 {
            let ratio = CGFloat(max(0, min(1, (value - range.lower) / (range.upper - range.lower))))
            let y = plot.maxY - plot.height * ratio
            grid.move(to: CGPoint(x: plot.minX, y: y))
            grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            let label = Text(TransferFormat.speedCompact(value))
                .font(.system(size: 6.5, weight: .medium, design: .monospaced))
                .foregroundColor(themeManager.textSecondary)
            context.draw(label, at: CGPoint(x: plot.minX - 3, y: y), anchor: .trailing)
            value += range.step
            count += 1
        }
        context.stroke(grid, with: .color(themeManager.subtleFill(0.07)),
                       style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))

        guard hasCurve else { return }

        var vertical = Path()
        for (index, fraction) in fractions.enumerated() {
            let x = plot.minX + plot.width * CGFloat(lastFraction * fraction)
            vertical.move(to: CGPoint(x: x, y: plot.minY))
            vertical.addLine(to: CGPoint(x: x, y: plot.maxY))

            let anchor: UnitPoint = fraction == 0 ? .topLeading : (fraction == 1 ? .topTrailing : .top)
            let label = Text(index < labels.count ? labels[index] : "")
                .font(.system(size: 6.5, weight: .medium, design: .monospaced))
                .foregroundColor(themeManager.textSecondary)
            context.draw(label, at: CGPoint(x: x, y: plot.maxY + 3), anchor: anchor)
        }
        context.stroke(vertical, with: .color(themeManager.subtleFill(0.06)),
                       style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
    }

    private func drawAverageLine(_ context: inout GraphicsContext, plot: CGRect,
                                 range: (lower: Double, upper: Double, step: Double)) {
        guard metrics.averageSpeed > 0 else { return }
        let ratio = CGFloat(max(0, min(1, (metrics.averageSpeed - range.lower) / (range.upper - range.lower))))
        let y = plot.maxY - plot.height * ratio
        var line = Path()
        line.move(to: CGPoint(x: plot.minX, y: y))
        line.addLine(to: CGPoint(x: plot.maxX, y: y))
        context.stroke(line, with: .color(color.opacity(0.30)),
                       style: StrokeStyle(lineWidth: 0.7, dash: [4, 3]))
    }

    private func drawIdle(_ context: inout GraphicsContext, plot: CGRect) {
        var path = Path()
        let y = plot.midY
        path.move(to: CGPoint(x: plot.minX, y: y))
        path.addLine(to: CGPoint(x: plot.maxX, y: y))
        context.stroke(path, with: .color(color.opacity(0.30)),
                       style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 3]))
    }

    private func drawArea(_ context: inout GraphicsContext, plot: CGRect, points: [CGPoint]) {
        var area = tracePath(points)
        guard let first = points.first, let last = points.last else { return }
        area.addLine(to: CGPoint(x: last.x, y: plot.maxY))
        area.addLine(to: CGPoint(x: first.x, y: plot.maxY))
        area.closeSubpath()
        context.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [color.opacity(0.22), color.opacity(0.0)]),
                startPoint: CGPoint(x: 0, y: plot.minY),
                endPoint: CGPoint(x: 0, y: plot.maxY)
            )
        )
    }

    private func drawTrace(_ context: inout GraphicsContext, points: [CGPoint]) {
        let path = tracePath(points)
        context.stroke(path, with: .color(color.opacity(0.08)),
                       style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(color.opacity(0.16)),
                       style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(color.opacity(0.30)),
                       style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(color),
                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }

    private func drawNodes(_ context: inout GraphicsContext, points: [CGPoint]) {
        let radius: CGFloat = points.count > 240 ? 1.0 : 1.2
        var path = Path()
        for point in points {
            path.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius,
                                       width: radius * 2, height: radius * 2))
        }
        context.fill(path, with: .color(color.opacity(0.95)))
    }

    private func drawPeak(_ context: inout GraphicsContext, plot: CGRect,
                          range: (lower: Double, upper: Double, step: Double)) {
        guard metrics.peakSpeed > 0 else { return }
        let x = plot.minX + plot.width * CGFloat(peakFraction)
        let ratio = CGFloat(max(0, min(1, (metrics.peakSpeed - range.lower) / (range.upper - range.lower))))
        let y = plot.maxY - plot.height * ratio
        let ring = CGRect(x: x - 2.6, y: y - 2.6, width: 5.2, height: 5.2)
        context.stroke(Path(ellipseIn: ring), with: .color(color.opacity(0.85)), lineWidth: 1)

        let labelX = min(max(x, plot.minX + 11), plot.maxX - 11)
        let label = Text(TransferFormat.speedCompact(metrics.peakSpeed))
            .font(.system(size: 6, weight: .semibold, design: .monospaced))
            .foregroundColor(color.opacity(0.85))
        context.draw(label, at: CGPoint(x: labelX, y: max(plot.minY + 6, y - 4)), anchor: .bottom)
    }

    private func drawHead(_ context: inout GraphicsContext, plot: CGRect,
                          points: [CGPoint], pulse: Double, pulsing: Bool) {
        guard let last = points.last else { return }

        var dashed = Path()
        dashed.move(to: CGPoint(x: last.x, y: plot.minY))
        dashed.addLine(to: CGPoint(x: last.x, y: plot.maxY))
        context.stroke(dashed, with: .color(color.opacity(0.22)),
                       style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

        let dot = CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)
        context.fill(Path(ellipseIn: dot.insetBy(dx: -7, dy: -7)), with: .color(color.opacity(0.08)))
        context.fill(Path(ellipseIn: dot.insetBy(dx: -4, dy: -4)), with: .color(color.opacity(0.14)))
        context.fill(Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)), with: .color(color.opacity(0.35)))
        context.fill(Path(ellipseIn: dot), with: .color(color))
        let core = CGRect(x: last.x - 1.5, y: last.y - 1.5, width: 3, height: 3)
        context.fill(Path(ellipseIn: core), with: .color(Color.white.opacity(0.95)))

        if pulsing {
            let ringRadius = 3 + 8 * CGFloat(pulse)
            let ring = CGRect(x: last.x - ringRadius, y: last.y - ringRadius,
                              width: ringRadius * 2, height: ringRadius * 2)
            context.stroke(Path(ellipseIn: ring),
                           with: .color(color.opacity(0.45 * (1 - pulse))),
                           lineWidth: 1.4)
            let innerPulse = (pulse + 0.5).truncatingRemainder(dividingBy: 1)
            let innerRadius = 3 + 6 * CGFloat(innerPulse)
            let inner = CGRect(x: last.x - innerRadius, y: last.y - innerRadius,
                               width: innerRadius * 2, height: innerRadius * 2)
            context.stroke(Path(ellipseIn: inner),
                           with: .color(color.opacity(0.30 * (1 - innerPulse))),
                           lineWidth: 1)
        }
    }

    private func tracePath(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }
        for index in 1..<points.count {
            path.addLine(to: points[index])
        }
        return path
    }

    private func elapsedLabel(at fraction: Double) -> String {
        guard let first = samples.first, let last = samples.last, fraction > 0 else { return "0:00" }
        let firstBytes = Double(first.bytes)
        let lastBytes = Double(max(last.bytes, metrics.completedBytes))
        let target = firstBytes + (lastBytes - firstBytes) * fraction
        var low = 0
        var high = samples.count - 1
        while low < high {
            let mid = (low + high) / 2
            if Double(samples[mid].bytes) < target {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low > 0,
           abs(Double(samples[low - 1].bytes) - target) < abs(Double(samples[low].bytes) - target) {
            low -= 1
        }
        let firstElapsed = sampleElapsed(first)
        return TransferFormat.clock(max(0, sampleElapsed(samples[low]) - firstElapsed))
    }
}
