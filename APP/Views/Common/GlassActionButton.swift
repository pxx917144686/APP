import SwiftUI

struct GlassActionButton: View {
    enum Phase: Equatable {
        case idle
        case pending
        case success
    }

    struct Sweep: Equatable {
        var from: SweepCenter.Origin = .top
        var colors: [Color]? = nil

        init(from: SweepCenter.Origin = .top, colors: [Color]? = nil) {
            self.from = from
            self.colors = colors
        }
    }

    static let greenWave: [Color] = [
        Color(hex: "#009646"), Color(hex: "#35BA00"),
        Color(hex: "#8CEB5A"), Color(hex: "#C4FF78")
    ]
    static let blueWave: [Color] = [
        Color(hex: "#0B3FB8"), Color(hex: "#0A6CFF"),
        Color(hex: "#5AA9FF"), Color(hex: "#D6E9FF")
    ]

    let title: String
    let pendingLabel: String
    let successLabel: String
    let action: (@MainActor () async throws -> Bool)?
    var change: (() -> Void)? = nil
    var resetKey: Int = 0
    var externalPhase: Phase? = nil
    var onTap: (() -> Void)? = nil
    var errorLabel: String? = nil
    var onActionError: ((Error) -> Void)? = nil
    var resetAfter: Int = 0
    var width: CGFloat? = 78
    var height: CGFloat = 32
    var fontSize: CGFloat = 12
    var icon: String? = nil
    var tintColor: Color? = nil
    var successTint: Color = Color(hex: "#30D158")
    var waveColors: [Color] = GlassActionButton.greenWave
    var showsSuccess: Bool = true
    var sweep: Sweep? = nil
    var droplet: Bool = true

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var localPhase: Phase = .idle
    @State private var merged: CGFloat = 0
    @State private var labelWidth: CGFloat = 0
    @State private var buttonFrame: CGRect = .zero
    @State private var runID: Int = 0
    @State private var labelGeneration: Int = 0
    @State private var animateLabels = false
    @State private var leanToken = UUID()
    @State private var failed = false
    @State private var swell: CGFloat = 0
    @State private var swellToken: Int = 0
    @State private var resetToken: Int = 0

    private var phase: Phase {
        externalPhase ?? localPhase
    }

    private var usesDropletLayout: Bool {
        droplet && width == nil
    }

    private var labelFont: Font {
        .app(size: fontSize, weight: .semibold)
    }

    private var currentTitle: String {
        switch phase {
        case .idle: return idleTitle
        case .pending: return pendingLabel
        case .success: return successLabel
        }
    }

    private var idleTitle: String {
        failed ? (errorLabel ?? title) : title
    }

    private var dropletSize: CGFloat { height }
    private var dropletGap: CGFloat { height * GlassActionStyle.dropletGapRatio }
    private var leftPad: CGFloat { (height * 0.5).rounded() }
    private var idleTrailing: CGFloat { (height * GlassActionStyle.idleTrailingRatio).rounded() }

    private var activeTint: Color? {
        phase == .success ? successTint : tintColor
    }

    private var mergedSlot: CGFloat {
        GlassActionStyle.mergedSlot(for: height)
    }

    private var idlePillWidth: CGFloat { labelWidth + leftPad + idleTrailing }
    private var mergedPillWidth: CGFloat { labelWidth + leftPad + mergedSlot }
    private var idleTotalWidth: CGFloat { idlePillWidth + dropletGap + dropletSize }

    private var pillWidth: CGFloat {
        lerp(idlePillWidth, mergedPillWidth, merged)
    }

    private var totalWidth: CGFloat {
        lerp(idleTotalWidth, mergedPillWidth, merged)
    }

    private var dropletX: CGFloat {
        let apart = idlePillWidth + dropletGap
        let together = mergedPillWidth - mergedSlot / 2 - dropletSize / 2
        return lerp(apart, together, merged)
    }

    private var mergeProgress: CGFloat {
        min(max(merged, 0), 1)
    }

    private var dropletPresence: CGFloat {
        1 - dropletSmoothstep(0.40, 0.90, mergeProgress)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * min(max(t, 0), 1)
    }

    private func dropletSmoothstep(_ lower: CGFloat, _ upper: CGFloat, _ value: CGFloat) -> CGFloat {
        let t = min(max((value - lower) / (upper - lower), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private var foregroundColor: Color {
        if usesDropletLayout {
            return tintColor != nil ? Color.white : themeManager.capsuleForeground
        }
        return phase == .success
            ? Color(hex: "#0B1A0F")
            : (tintColor != nil ? Color.white : themeManager.capsuleForeground)
    }

    var body: some View {
        Group {
            if usesDropletLayout {
                dropletButton
            } else {
                compactButton
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(currentTitle)
        .background(labelSizer)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: GlassActionButtonFrameKey.self,
                    value: proxy.frame(in: .global)
                )
            }
        )
        .onPreferenceChange(GlassActionButtonFrameKey.self) { frame in
            if buttonFrame != frame { buttonFrame = frame }
        }
        .onPreferenceChange(GlassActionLabelWidthKey.self) { measured in
            guard abs(measured - labelWidth) > 0.25 else { return }
            if reduceMotion {
                labelWidth = measured
            } else {
                withAnimation(GlassActionStyle.labelWidth) { labelWidth = measured }
            }
        }
        .onChange(of: resetKey) { _, _ in handleReset() }
        .onChange(of: externalPhase) { old, new in handleExternalChange(old, new) }
        .onChange(of: phase) { old, new in handlePhaseChange(old, new) }
        .onAppear(perform: prepareInitialPhase)
    }

    private var compactButton: some View {
        Button(action: press) {
            HStack(spacing: 6) {
                if phase == .pending {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: foregroundColor))
                        .scaleEffect(0.6)
                        .frame(width: 13, height: 13)
                } else if phase == .success {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                }

                Text(currentTitle)
                    .font(labelFont)
                    .lineLimit(1)
            }
            .foregroundStyle(foregroundColor)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .liquidGlassActionCapsule(
                tint: phase == .success ? successTint : tintColor,
                interactive: true
            )
            .contentShape(Capsule())
        }
    }

    private var dropletButton: some View {
        Button(action: press) {
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    spelledLabel
                }
                .padding(.leading, leftPad)
                .frame(width: pillWidth, height: height, alignment: .leading)
                .liquidGlassActionCapsule(
                    tint: activeTint,
                    interactive: true
                )
                .overlay {
                    successGlow(intensity: 0.85 * swell)
                }

                ViscousDropletBridge(
                    progress: merged,
                    idlePillWidth: idlePillWidth,
                    mergedPillWidth: mergedPillWidth,
                    dropletSize: dropletSize,
                    dropletGap: dropletGap,
                    mergedSlot: mergedSlot,
                    height: height,
                    tint: activeTint
                )

                if merged < 0.999 {
                    Circle()
                        .fill(Color.clear)
                        .frame(width: dropletSize, height: dropletSize)
                        .liquidGlassActionCapsule(
                            tint: activeTint,
                            interactive: false
                        )
                        .opacity(Double(dropletPresence))
                        .offset(x: dropletX)
                        .allowsHitTesting(false)
                }

                dropletIndicator
                    .frame(width: dropletSize, height: dropletSize)
                    .offset(x: dropletX)
                    .animation(
                        reduceMotion ? nil : .easeOut(duration: 0.22),
                        value: phase
                    )
            }
            .frame(width: totalWidth, height: height, alignment: .topLeading)
            .scaleEffect(1 + swell * 0.04)
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func successGlow(intensity: CGFloat) -> some View {
        if intensity > 0.005, phase == .success {
            Capsule()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(Double(min(1, intensity))),
                            Color.white.opacity(0)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: max(height, 40) * 0.95
                    )
                )
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
    }

    private var spelledLabel: some View {
        SpelledLabel(text: currentTitle, font: labelFont, animate: animateLabels)
            .id("\(labelGeneration)")
            .accessibilityHidden(true)
    }

    private var labelSizer: some View {
        Text(currentTitle)
            .font(labelFont)
            .lineLimit(1)
            .fixedSize()
            .hidden()
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: GlassActionLabelWidthKey.self,
                        value: proxy.size.width
                    )
                }
            )
    }

    @ViewBuilder
    private var dropletIndicator: some View {
        switch phase {
        case .pending:
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: foregroundColor))
                .tint(foregroundColor)
                .scaleEffect(0.62)
        case .success:
            GlassCheckmark(color: foregroundColor, size: height * 0.38)
        case .idle:
            Image(systemName: icon ?? "arrow.right")
                .font(.system(size: height * 0.375, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .offset(x: icon == nil ? -height * 0.03 : 0)
        }
    }

    private func press() {
        if action != nil {
            guard phase == .idle else { return }
            run()
        } else {
            onTap?()
        }
    }

    @MainActor
    private func run() {
        guard let action, phase == .idle else { return }
        runID += 1
        let id = runID
        failed = false
        swellToken += 1
        Haptics.soft()
        setLocalPhase(.pending)
        let started = Date()

        if let sweep, !reduceMotion, externalPhase == nil {
            SweepCenter.shared.beginLean(id: leanToken, origin: resolvedSweepOrigin(sweep.from))
        }

        Task { @MainActor in
            do {
                let succeeded = try await action()
                guard id == runID else { return }
                guard succeeded else {
                    failAction(with: GlassActionFailed(), id: id)
                    return
                }

                guard showsSuccess else {
                    setLocalPhase(.idle)
                    SweepCenter.shared.endLean(id: leanToken)
                    change?()
                    return
                }
                setLocalPhase(.success)

                if let sweep, !reduceMotion {
                    let remaining = max(0, GlassActionStyle.sweepLeadTime - Date().timeIntervalSince(started))
                    if remaining > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                    }
                    guard id == runID, phase == .success else { return }
                    fireSweep(sweep)
                } else {
                    try? await Task.sleep(nanoseconds: GlassActionStyle.settleDelay)
                    guard id == runID else { return }
                    SweepCenter.shared.endLean(id: leanToken)
                    change?()
                }
            } catch {
                guard id == runID else { return }
                failAction(with: error, id: id)
            }
        }
    }

    @MainActor
    private func failAction(with error: Error, id: Int) {
        guard id == runID else { return }
        if externalPhase == nil {
            failed = true
            setLocalPhase(.idle)
        }
        SweepCenter.shared.endLean(id: leanToken)
        if externalPhase != nil, let errorLabel {
            announce(errorLabel)
        }
        onActionError?(error)
    }

    private func setLocalPhase(_ new: Phase) {
        if reduceMotion {
            localPhase = new
        } else {
            withAnimation(GlassActionStyle.phaseSpring) {
                localPhase = new
            }
        }
    }

    private func handlePhaseChange(_ old: Phase, _ new: Phase) {
        guard old != new else { return }
        labelGeneration += 1
        animateLabels = true
        resetToken += 1
        let target: CGFloat = new == .idle ? 0 : 1
        if reduceMotion {
            merged = target
        } else {
            withAnimation(GlassActionStyle.mergeSpring) {
                merged = target
            }
        }

        if new == .success {
            playSuccessSwell()
            scheduleResetAfterSuccess()
        } else {
            endSuccessSwell()
        }
        if new == .idle {
            SweepCenter.shared.endLean(id: leanToken)
        }
        if new == .pending || new == .success {
            announce(currentTitle)
        } else if new == .idle, failed, let errorLabel {
            announce(errorLabel)
        }
    }

    private func playSuccessSwell() {
        swellToken += 1
        let token = swellToken
        guard !reduceMotion else {
            swell = 0
            return
        }
        withAnimation(GlassActionStyle.swellSpring) {
            swell = 1
        }
        let letters = Double(currentTitle.count)
        let entrance = GlassActionStyle.letterDuration + GlassActionStyle.letterStagger * max(0, letters - 1)
        let hold = max(entrance, GlassActionStyle.checkEntrance) + GlassActionStyle.successWait
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
            guard token == swellToken else { return }
            withAnimation(GlassActionStyle.releaseSpring) {
                swell = 0
            }
        }
    }

    private func endSuccessSwell() {
        swellToken += 1
        guard swell != 0 else { return }
        if reduceMotion {
            swell = 0
        } else {
            withAnimation(GlassActionStyle.settleSpring) {
                swell = 0
            }
        }
    }

    private func scheduleResetAfterSuccess() {
        guard resetAfter > 0, externalPhase == nil else { return }
        let token = resetToken
        let delay = resetAfter
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000)
            guard token == resetToken, phase == .success, externalPhase == nil else { return }
            failed = false
            setLocalPhase(.idle)
        }
    }

    private func handleReset() {
        runID += 1
        resetToken += 1
        failed = false
        animateLabels = true
        labelGeneration += 1
        if externalPhase == nil {
            setLocalPhase(.idle)
        }
        if reduceMotion {
            merged = 0
        } else {
            withAnimation(GlassActionStyle.resetSpring) {
                merged = 0
            }
        }
        endSuccessSwell()
        SweepCenter.shared.endLean(id: leanToken)
    }

    private func handleExternalChange(_ old: Phase?, _ new: Phase?) {
        guard let new, old != new else { return }
        switch new {
        case .pending:
            if let sweep, !reduceMotion {
                SweepCenter.shared.beginLean(id: leanToken, origin: resolvedSweepOrigin(sweep.from))
            }
        case .success:
            if let sweep, !reduceMotion {
                SweepCenter.shared.beginLean(id: leanToken, origin: resolvedSweepOrigin(sweep.from))
                fireSweep(sweep)
            } else if reduceMotion, sweep != nil {
                SweepCenter.shared.endLean(id: leanToken)
                change?()
            }
        case .idle:
            SweepCenter.shared.endLean(id: leanToken)
        }
    }

    private func prepareInitialPhase() {
        merged = phase == .idle ? 0 : 1
        animateLabels = phase != .idle
    }

    private func resolvedSweepOrigin(_ origin: SweepCenter.Origin) -> SweepCenter.Origin {
        guard origin == .center else { return origin }
        guard buttonFrame.width > 0, buttonFrame.height > 0 else { return .center }
        return .point(CGPoint(x: buttonFrame.midX, y: buttonFrame.midY))
    }

    private func fireSweep(_ sweep: Sweep) {
        if reduceMotion {
            SweepCenter.shared.endLean(id: leanToken)
            change?()
            return
        }
        let colors = sweep.colors ?? (waveColors.isEmpty ? SweepCenter.defaultColors : waveColors)
        SweepCenter.shared.sweep(
            from: resolvedSweepOrigin(sweep.from),
            colors: colors,
            work: {},
            change: { change?() }
        )
    }

    private func announce(_ message: String) {
        guard voiceOverEnabled, !message.isEmpty else { return }
        AccessibilityNotification.Announcement(message).post()
    }
}

enum GlassActionStyle {
    static let phaseSpring = Animation.spring(response: 0.36, dampingFraction: 0.78)
    static let mergeSpring = Animation.spring(response: 0.42, dampingFraction: 0.74)
    static let resetSpring = Animation.spring(response: 0.44, dampingFraction: 0.68)
    static let swellSpring = Animation.spring(response: 0.28, dampingFraction: 0.55)
    static let releaseSpring = Animation.spring(response: 0.42, dampingFraction: 0.72)
    static let settleSpring = Animation.spring(response: 0.4, dampingFraction: 0.74)
    static let labelWidth = Animation.easeOut(duration: 0.28)
    static let letter = Animation.easeOut(duration: 0.25)
    static let check = Animation.easeOut(duration: 0.45).delay(0.08)
    static let dropletGapRatio: CGFloat = 0.25
    static let idleTrailingRatio: CGFloat = 0.375
    static let letterDuration = 0.25
    static let checkEntrance = 0.54
    static let successWait = 0.6
    static let sweepLeadTime = 1.5
    static let settleDelay: UInt64 = 700_000_000
    static let letterStagger = 0.01
    static let letterBlur: CGFloat = 9
    static let letterOffset: CGFloat = 4
    static let stretchReturn = Animation.spring(response: 0.28, dampingFraction: 0.434)
    static let stretchFollow = Animation.easeOut(duration: 0.18)
    static let grabMax: CGFloat = 44
    static let grabMaxHorizontal: CGFloat = 24
    static let grabDeadZone: CGFloat = 6
    static let grabGain: CGFloat = 0.7

    static func mergedSlot(for height: CGFloat) -> CGFloat {
        switch height {
        case 32: return 30
        case 40: return 36
        case 48: return 42
        default: return (height * 0.9).rounded()
        }
    }
}

private struct SpelledLabel: View {
    let text: String
    let font: Font
    let animate: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { index, character in
                SpelledLetter(
                    character: String(character),
                    font: font,
                    delay: Double(index) * GlassActionStyle.letterStagger,
                    animate: animate && !reduceMotion
                )
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

private struct SpelledLetter: View {
    let character: String
    let font: Font
    let delay: Double
    let animate: Bool

    @State private var shown = false

    var body: some View {
        Text(character)
            .font(font)
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || !animate ? 0 : GlassActionStyle.letterBlur)
            .offset(y: shown || !animate ? 0 : GlassActionStyle.letterOffset)
            .onAppear {
                guard animate else {
                    shown = true
                    return
                }
                withAnimation(
                    GlassActionStyle.letter.delay(delay)
                ) {
                    shown = true
                }
            }
    }
}

private struct GlassCheckmark: View {
    let color: Color
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        GlassCheckmarkShape()
            .trim(from: 0, to: progress)
            .stroke(
                color,
                style: StrokeStyle(
                    lineWidth: max(1.8, size * 0.17),
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: size, height: size)
            .onAppear {
                if reduceMotion {
                    progress = 1
                } else {
                    withAnimation(GlassActionStyle.check) {
                        progress = 1
                    }
                }
            }
    }
}

private struct GlassCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(
            to: CGPoint(
                x: rect.minX + rect.width * 0.16,
                y: rect.minY + rect.height * 0.54
            )
        )
        path.addLine(
            to: CGPoint(
                x: rect.minX + rect.width * 0.42,
                y: rect.minY + rect.height * 0.80
            )
        )
        path.addLine(
            to: CGPoint(
                x: rect.minX + rect.width * 0.86,
                y: rect.minY + rect.height * 0.22
            )
        )
        return path
    }
}

private struct GlassActionFailed: Error {}

private struct GlassActionLabelWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct GlassActionButtonFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

private struct GlassActionButtonPreview: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var paid = false
    @State private var order = 0

    var body: some View {
        ZStack {
            LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                .liquidLens(cornerRadius: 28, rim: 30, strength: 14)

            VStack(spacing: 24) {
                Text(paid ? "Paid" : "$48.00")
                    .font(.system(size: 34, weight: .semibold, design: .default))
                    .monospacedDigit()
                    .foregroundStyle(themeManager.textPrimary)
                    .frame(height: 40, alignment: .bottom)

                GlassActionButton(
                    title: "Pay now",
                    pendingLabel: "Paying",
                    successLabel: "Paid",
                    action: {
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        return true
                    },
                    change: { paid = true },
                    resetKey: order,
                    width: nil,
                    height: 46,
                    fontSize: 15,
                    icon: "arrow.up",
                    tintColor: Color(hex: "#17181C"),
                    waveColors: GlassActionButton.greenWave,
                    sweep: .init(from: .center, colors: GlassActionButton.greenWave)
                )

                Group {
                    if paid {
                        Button {
                            paid = false
                            order += 1
                        } label: {
                            Text("Back to the order")
                                .font(.app(size: 13))
                                .foregroundStyle(themeManager.textSecondary)
                                .underline()
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("Two tickets, Friday at 20:00")
                            .font(.app(size: 13))
                            .foregroundStyle(themeManager.textSecondary)
                    }
                }
                .frame(height: 40)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(themeManager.backgroundPrimary)
    }
}

private struct GlassActionButtonDeployPreview: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var run = 0

    private let blue = GlassActionButton.blueWave

    var body: some View {
        ZStack {
            LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                .liquidLens(cornerRadius: 28, rim: 30, strength: 14)

            VStack(spacing: 24) {
                GlassActionButton(
                    title: "Deploy to production",
                    pendingLabel: "Deploying",
                    successLabel: "Deployed",
                    action: {
                        try? await Task.sleep(nanoseconds: 1_400_000_000)
                        return true
                    },
                    resetKey: run,
                    width: nil,
                    height: 48,
                    fontSize: 15,
                    tintColor: Color(hex: "#0A6CFF"),
                    successTint: Color(hex: "#0A6CFF"),
                    waveColors: blue,
                    sweep: .init(from: .center, colors: blue)
                )

                Button {
                    run += 1
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Start over")
                            .font(.app(size: 14))
                    }
                    .foregroundStyle(themeManager.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(themeManager.backgroundPrimary)
    }
}

#Preview("GlassActionButton · Pay now") {
    GlassActionButtonPreview()
        .environment(ThemeManager.shared)
}

#Preview("GlassActionButton · Deploy to production") {
    GlassActionButtonDeployPreview()
        .environment(ThemeManager.shared)
}
