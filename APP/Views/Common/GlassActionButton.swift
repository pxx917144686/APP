import SwiftUI

struct GlassActionButton: View {
    enum Phase: Equatable {
        case idle
        case pending
        case success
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
    let action: (@MainActor () async -> Bool)?
    var change: (() -> Void)? = nil
    var resetKey: Int = 0
    var externalPhase: Phase? = nil
    var onTap: (() -> Void)? = nil
    var width: CGFloat? = 78
    var height: CGFloat = 32
    var fontSize: CGFloat = 12
    var icon: String? = nil
    var tintColor: Color? = nil
    var successTint: Color = Color(hex: "#30D158")
    var waveColors: [Color] = GlassActionButton.greenWave
    var showsSuccess: Bool = true

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var localPhase: Phase = .idle

    private var phase: Phase {
        externalPhase ?? localPhase
    }

    var body: some View {
        Button {
            if action != nil {
                run()
            } else {
                onTap?()
            }
        } label: {
            label
        }
        .buttonStyle(.plain)
        .disabled(externalPhase != nil ? false : phase != .idle)
        .onChange(of: resetKey) { _, _ in
            localPhase = .idle
        }
        .onChange(of: externalPhase) { old, new in
            guard new == .success, old != .success, !reduceMotion else { return }
            SweepCenter.shared.sweep(
                from: .center,
                colors: waveColors,
                work: {},
                change: {}
            )
        }
    }

    @ViewBuilder
    private var label: some View {
        let isSuccess = phase == .success
        HStack(spacing: 6) {
            if phase == .pending {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: themeManager.capsuleForeground))
                    .scaleEffect(0.6)
                    .frame(width: 13, height: 13)
            } else if isSuccess {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
            } else if let icon {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
            }

            StaggeredLabel(text: currentTitle, font: .app(size: fontSize, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(
            isSuccess
                ? Color(hex: "#0B1A0F")
                : (tintColor != nil ? Color.white : themeManager.capsuleForeground)
        )
        .frame(width: width, height: height)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .liquidGlassActionCapsule(
            tint: isSuccess ? successTint : tintColor,
            interactive: true
        )
        .contentShape(Capsule())
    }

    private var currentTitle: String {
        switch phase {
        case .idle: return title
        case .pending: return pendingLabel
        case .success: return successLabel
        }
    }

    @MainActor
    private func run() {
        guard let action else { return }
        if externalPhase == nil {
            guard phase == .idle else { return }
        }
        localPhase = .pending
        Task { @MainActor in
            let succeeded = await action()
            if succeeded {
                if showsSuccess {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        localPhase = .success
                    }
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    if reduceMotion {
                        change?()
                    } else {
                        SweepCenter.shared.sweep(
                            from: .center,
                            colors: waveColors,
                            work: {},
                            change: { change?() }
                        )
                    }
                } else {
                    localPhase = .idle
                    change?()
                }
            } else {
                localPhase = .idle
            }
        }
    }
}

private struct GlassActionButtonPreview: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var paid = false
    @State private var order = 0

    var body: some View {
        ZStack {
            LiquidLensGrid(cols: 13, rows: 7, cell: 40, lineColor: .primary.opacity(0.1))
                .liquidLens(cornerRadius: 24, rim: 30, strength: 14)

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
                    waveColors: GlassActionButton.greenWave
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

#Preview("GlassActionButton · Pay now") {
    GlassActionButtonPreview()
        .environment(ThemeManager.shared)
}
