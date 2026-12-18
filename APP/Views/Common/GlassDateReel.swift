import SwiftUI

struct GlassDateReel: View {
    @Binding var value: Date
    var minuteStep: Int = 5
    var onValueChange: ((Date) -> Void)? = nil

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var yearIndex = 0
    @State private var monthIndex = 0
    @State private var dayIndex = 0
    @State private var hourIndex = 0
    @State private var minuteIndex = 0
    @State private var syncing = false
    @State private var appeared = false

    private let calendar = Calendar.current

    private var baseYear: Int { calendar.component(.year, from: Date()) }
    private var years: [Int] { Array((baseYear - 1)...(baseYear + 5)) }
    private var months: [String] { DateFormatter().shortMonthSymbols ?? [] }
    private var dayCount: Int {
        var comps = DateComponents()
        comps.year = years[min(yearIndex, years.count - 1)]
        comps.month = monthIndex + 1
        let days = calendar.range(of: .day, in: .month, for: calendar.date(from: comps) ?? Date())?.count ?? 30
        return days
    }
    private var days: [Int] { Array(1...dayCount) }
    private var hours: [Int] { Array(0...23) }
    private var minutes: [Int] {
        let step = max(1, minuteStep)
        return stride(from: 0, to: 60, by: step).map { $0 }
    }

    private var padded: (String) -> String { { $0.count == 1 ? "0" + $0 : $0 } }

    var body: some View {
        HStack(spacing: 0) {
            reel(
                items: years.map { String($0) },
                selection: $yearIndex,
                width: 72,
                id: "year"
            )
            reel(
                items: months,
                selection: $monthIndex,
                width: 56,
                id: "month"
            )
            reel(
                items: days.map { padded(String($0)) },
                selection: $dayIndex,
                width: 48,
                id: "day"
            )
            reel(
                items: hours.map { padded(String($0)) },
                selection: $hourIndex,
                width: 48,
                id: "hour"
            )
            reel(
                items: minutes.map { padded(String($0)) },
                selection: $minuteIndex,
                width: 48,
                id: "minute"
            )
        }
        .frame(height: 132)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(themeManager.fillPrimary.opacity(0.35))
                .frame(height: 34)
                .padding(.horizontal, 6)
                .allowsHitTesting(false)
        }
        .overlay {
            VStack {
                LinearGradient(colors: [.black.opacity(0.12), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 40)
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, .black.opacity(0.12)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 40)
            }
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear(perform: pullFromValue)
        .onChange(of: yearIndex) { _, _ in pushToValue() }
        .onChange(of: monthIndex) { _, _ in
            if dayIndex > dayCount - 1 {
                dayIndex = dayCount - 1
            }
            pushToValue()
        }
        .onChange(of: dayIndex) { _, _ in pushToValue() }
        .onChange(of: hourIndex) { _, _ in pushToValue() }
        .onChange(of: minuteIndex) { _, _ in pushToValue() }
        .onChange(of: value) { _, newValue in
            guard !syncing else { return }
            rollTo(newValue)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }


    private func reel(items: [String], selection: Binding<Int>, width: CGFloat, id: String) -> some View {
        Picker(id, selection: selection) {
            ForEach(items.indices, id: \.self) { index in
                Text(items[index])
                    .font(.app(size: 15, weight: .medium))
                    .foregroundStyle(themeManager.textPrimary)
                    .tag(index)
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .frame(width: width, height: 120)
        .clipped()
    }


    private var currentValue: Date {
        var comps = DateComponents()
        comps.year = years[min(yearIndex, years.count - 1)]
        comps.month = monthIndex + 1
        comps.day = days[min(dayIndex, days.count - 1)]
        comps.hour = hours[min(hourIndex, hours.count - 1)]
        comps.minute = minutes[min(minuteIndex, minutes.count - 1)]
        return calendar.date(from: comps) ?? Date()
    }

    private var accessibilitySummary: String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: currentValue)
    }

    private func pushToValue() {
        guard appeared else { return }
        syncing = true
        let date = currentValue
        value = date
        onValueChange?(date)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            syncing = false
        }
    }

    private func pullFromValue() {
        guard !appeared else { return }
        appeared = true
        rollTo(value, animated: false)
    }

    private func rollTo(_ date: Date, animated: Bool = true) {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let targetYearIndex = max(0, years.firstIndex(of: comps.year ?? baseYear) ?? 0)
        let targetMonthIndex = (comps.month ?? 1) - 1
        let y = years[min(targetYearIndex, years.count - 1)]
        let m = min(max(targetMonthIndex, 0), 11)
        var dayComps = DateComponents()
        dayComps.year = y
        dayComps.month = m + 1
        let daysInMonth = calendar.range(of: .day, in: .month, for: calendar.date(from: dayComps) ?? date)?.count ?? 30
        let targetDayIndex = min(max((comps.day ?? 1) - 1, 0), daysInMonth - 1)
        let targetHourIndex = comps.hour ?? 0
        let step = max(1, minuteStep)
        let targetMinuteIndex = ((comps.minute ?? 0) / step)

        func apply() {
            let anim = animated && !reduceMotion
            yearIndex = targetYearIndex
            func then(_ delay: Double, _ apply: @escaping () -> Void) {
                if anim {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) { apply() }
                    }
                } else {
                    apply()
                }
            }
            then(0.06) { monthIndex = m }
            then(0.12) { dayIndex = min(targetDayIndex, dayCount - 1) }
            then(0.18) { hourIndex = targetHourIndex }
            then(0.24) { minuteIndex = min(targetMinuteIndex, minutes.count - 1) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { syncing = false }
        }

        syncing = true
        if animated, !reduceMotion {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) { apply() }
        } else {
            apply()
        }
    }
}

#Preview("GlassDateReel · 定时发送") {
    struct Demo: View {
        @Environment(ThemeManager.self) private var themeManager
        @State private var value = {
            var d = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            d = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d) ?? d
            return d
        }()
        private let orange = Color(hex: "#F97316")
        private let purple = Color(hex: "#7C3AED")

        private var formatted: String {
            let f = DateFormatter()
            f.dateStyle = .full
            f.timeStyle = .short
            f.doesRelativeDateFormatting = true
            return f.string(from: value)
        }

        private func nextHour() {
            let h = Calendar.current.component(.hour, from: Date())
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            comps.hour = min(h + 1, 23)
            comps.minute = 0
            if let d = Calendar.current.date(from: comps) { value = d }
        }
        private func tomorrowNine() {
            var d = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            d = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d) ?? d
            value = d
        }
        private func nextMondayNine() {
            let today = Calendar.current.component(.weekday, from: Date())
            let offset = (9 - today) % 7
            var d = Calendar.current.date(byAdding: .day, value: offset == 0 ? 7 : offset, to: Date()) ?? Date()
            d = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d) ?? d
            value = d
        }

        var body: some View {
            VStack(spacing: 20) {
                GlassDateReel(value: $value, minuteStep: 5)

                HStack(spacing: 8) {
                    GlassButton(title: "In an hour", size: .sm, paneTint: orange) { nextHour() }
                    GlassButton(title: "Tomorrow, 9:00", size: .sm) { tomorrowNine() }
                    GlassButton(title: "Monday, 9:00", size: .sm, paneTint: purple) { nextMondayNine() }
                }

                Text(formatted)
                    .font(.app(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(themeManager.textSecondary)
                    .frame(height: 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.backgroundPrimary)
        }
    }

    return Demo()
        .environment(ThemeManager.shared)
}
