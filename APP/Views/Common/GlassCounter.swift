import SwiftUI

struct GlassCounter: View {
    let value: Double
    var locale: Locale = .current
    var maximumFractionDigits: Int = 1
    var fontSize: CGFloat = 56
    var weight: Font.Weight = .semibold
    var color: Color = .primary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var formatted: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        formatter.maximumFractionDigits = maximumFractionDigits
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(formatted.enumerated()), id: \.offset) { _, char in
                if char.isNumber, let digit = char.wholeNumberValue {
                    DrumDigit(
                        digit: digit,
                        fontSize: fontSize,
                        weight: weight,
                        color: color,
                        reduceMotion: reduceMotion
                    )
                } else {
                    Text(String(char))
                        .font(.system(size: fontSize, weight: weight))
                        .foregroundStyle(color)
                        .monospacedDigit()
                        .transition(.opacity)
                }
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(formatted)
    }
}

struct DrumDigit: View {
    let digit: Int
    var fontSize: CGFloat
    var weight: Font.Weight
    var color: Color
    var reduceMotion: Bool
    var design: Font.Design = .default
    @State private var lineHeight: CGFloat = 0

    private var digitFont: Font {
        .system(size: fontSize, weight: weight, design: design)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Text("0")
                .font(digitFont)
                .foregroundStyle(Color.clear)
                .fixedSize()
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { lineHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { _, height in lineHeight = height }
                    }
                }

            if lineHeight > 1 {
                VStack(spacing: 0) {
                    ForEach(0..<10, id: \.self) { i in
                        Text(String(i))
                            .font(digitFont)
                            .foregroundStyle(color)
                            .frame(height: lineHeight)
                    }
                }
                .offset(y: -CGFloat(digit) * lineHeight)
            }
        }
        .frame(height: lineHeight > 1 ? lineHeight : fontSize * 1.15, alignment: .top)
        .clipped()
        .animation(
            reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.86),
            value: digit
        )
    }
}

#Preview("GlassCounter") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager
        @State private var range = "week"
        private let distance: [String: Double] = [
            "day": 8.4, "week": 52.1, "month": 214, "year": 2480
        ]

        var body: some View {
            VStack(spacing: 24) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    GlassCounter(
                        value: distance[range] ?? 0,
                        locale: Locale(identifier: "en_US"),
                        fontSize: 56,
                        color: themeManager.textPrimary
                    )
                    Text("km")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(themeManager.textSecondary)
                }
                Text("Distance this \(range)")
                    .font(.app(size: 13))
                    .foregroundStyle(themeManager.textSecondary)

                LiquidGlassTabs(
                    options: ["day", "week", "month", "year"],
                    label: { $0.capitalized },
                    selection: $range,
                    size: .lg
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
