import SwiftUI
import UIKit
struct LiquidGlassReel: View {
    var entries: [String]
    @Binding var selection: Int
    var rowHeight: CGFloat = 40
    var visibleRows: Int = 5
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var dragRows: CGFloat = 0
    private let settleSpring = Animation.interactiveSpring(response: 0.36, dampingFraction: 1.04)
    private let stretchLimit: CGFloat = 3
    private let stretchResistance: CGFloat = 0.5
    private var centerFloat: CGFloat {
        CGFloat(selection) - dragRows
    }
    var body: some View {
        GeometryReader { geo in
            let height = rowHeight * CGFloat(visibleRows)
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themeManager.surfacePrimary.opacity(0.5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                    )
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.ultraThinMaterial))
                ForEach(entries.indices, id: \.self) { i in
                    let rel = CGFloat(i) - centerFloat
                    let distance = abs(rel)
                    if distance < CGFloat(visibleRows) {
                        Text(entries[i])
                            .font(.app(size: distance < 0.5 ? 16 : 14, weight: distance < 0.5 ? .semibold : .regular))
                            .foregroundColor(themeManager.textPrimary.opacity(distance < 0.5 ? 1 : max(0.15, 0.8 - distance * 0.28)))
                            .blur(radius: min(distance * 0.8, 2))
                            .scaleEffect(1 - min(distance * 0.1, 0.2))
                            .rotation3DEffect(.degrees(-rel * 14), axis: (x: 1, y: 0, z: 0), perspective: 0.7)
                            .frame(height: rowHeight)
                            .frame(maxWidth: .infinity)
                            .offset(y: rel * rowHeight)
                    }
                }
            }
            .frame(width: geo.size.width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.22),
                        .init(color: .black, location: 0.78),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .overlay(alignment: .center) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(themeManager.accentColor.opacity(0.35), lineWidth: 1)
                    .frame(height: rowHeight + 6)
                    .padding(.horizontal, 10)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(reelGesture(height: height))
            .overlay {
                VStack(spacing: 0) {
                    tapZone { step(-1) }
                    Color.clear.frame(height: rowHeight)
                    tapZone { step(1) }
                }
            }
        }
        .frame(height: rowHeight * CGFloat(visibleRows))
    }
    @ViewBuilder
    private func tapZone(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private func reelGesture(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let raw = CGFloat(value.translation.height) / rowHeight
                dragRows = rubberBand(-raw)
            }
            .onEnded { value in
                let raw = CGFloat(value.translation.height) / rowHeight
                let projected = rubberBand(-raw) + CGFloat(value.predictedEndTranslation.height - value.translation.height) / rowHeight * 0.4
                let target = Int((CGFloat(selection) + dragRows - projected * -1).rounded())
                withAnimation(settleSpring) {
                    selection = min(max(target, 0), entries.count - 1)
                    dragRows = 0
                }
            }
    }
    private func rubberBand(_ d: CGFloat) -> CGFloat {
        let maxRow = CGFloat(entries.count - 1)
        let target = CGFloat(selection) + d
        if target < 0 {
            let over = -target
            return -rubber(over)
        }
        if target > maxRow {
            let over = target - maxRow
            return maxRow - CGFloat(selection) + rubber(over)
        }
        return d
    }
    private func rubber(_ d: CGFloat) -> CGFloat {
        stretchLimit * d / (d + stretchLimit / stretchResistance)
    }
    private func step(_ delta: Int) {
        let next = min(max(selection + delta, 0), entries.count - 1)
        guard next != selection else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(settleSpring) {
            selection = next
        }
    }
}
struct LiquidGlassCarousel<Item: Identifiable, Card: View>: View {
    var items: [Item]
    @Binding var index: Int
    var sideScale: CGFloat = 0.9
    var spacing: CGFloat = 16
    @ViewBuilder var card: (Item) -> Card
    @State private var dragX: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width * 0.78
            HStack(spacing: spacing) {
                ForEach(items.indices, id: \.self) { i in
                    let rel = CGFloat(i) - scrollFloat
                    card(items[i])
                        .frame(width: width)
                        .scaleEffect(1 - min(abs(rel), 1) * (1 - sideScale))
                        .opacity(1 - min(abs(rel), 1) * 0.45)
                        .blur(radius: min(abs(rel) * 1.5, 4))
                }
            }
            .frame(height: geo.size.height, alignment: .center)
            .offset(x: geo.size.width / 2 - width / 2 - scrollFloat * (width + spacing) + dragX)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        dragX = value.translation.width
                    }
                    .onEnded { value in
                        let translation: CGFloat = -value.translation.width
                        let projectedShift: CGFloat = (value.predictedEndTranslation.width - value.translation.width) * 0.3
                        let stepWidth: CGFloat = width + spacing
                        let direction: CGFloat = translation < 0 ? 1 : -1
                        let rawShift: CGFloat = (translation - projectedShift) / stepWidth + 0.5 * direction
                        let shift = Int(rawShift.rounded())
                        withAnimation(.spring(response: 0.63, dampingFraction: 0.8)) {
                            index = min(max(index + max(-3, min(3, shift)), 0), items.count - 1)
                            dragX = 0
                        }
                    }
            )
        }
    }
    private var scrollFloat: CGFloat {
        CGFloat(index) - dragX / 1
    }
}
struct LiquidGlassGroupItem {
    var icon: String
    var title: String
    var action: () -> Void
}
struct LiquidGlassButtonGroup: View {
    var items: [LiquidGlassGroupItem]
    var vertical: Bool = false
    var tint: Color = .primary
    @State private var pressedIndex: Int?
    var body: some View {
        let stack = VStack(spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                if i > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.2))
                        .frame(height: 0.8)
                        .padding(.horizontal, 10)
                }
                itemButton(i)
            }
        }
        let row = HStack(spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                if i > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.2))
                        .frame(width: 0.8)
                        .padding(.vertical, 8)
                }
                itemButton(i)
            }
        }
        Group {
            if vertical { stack } else { row }
        }
        .padding(6)
        .background {
            GlassSurface(cornerRadius: 16, showsHighlight: true) {
                Color.clear
            }
        }
        .scaleEffect(pressedIndex != nil ? 1.02 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: pressedIndex)
    }
    @ViewBuilder
    private func itemButton(_ i: Int) -> some View {
        Button {
            items[i].action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: items[i].icon)
                    .font(.app(size: 13, weight: .semibold))
                Text(items[i].title)
                    .font(.app(size: 13, weight: .semibold))
            }
            .foregroundColor(tint.opacity(pressedIndex == i ? 1 : 0.75))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(pressedIndex == i ? 1.05 : 1)
        .onLongPressGesture(minimumDuration: .infinity, pressing: { pressing in
            pressedIndex = pressing ? i : nil
        }, perform: {})
    }
}
struct LiquidGlassPopover<Content: View>: View {
    var icon: String
    @ViewBuilder var content: () -> Content
    @State private var open = false
    var body: some View {
        Button {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) {
                open.toggle()
            }
        } label: {
            Image(systemName: icon)
                .font(.app(size: 14, weight: .semibold))
                .frame(width: 36, height: 36)
        }
        .buttonStyle(LiquidGlassPressStyle(swell: 0.95))
        .overlay(alignment: .top) {
            if open {
                VStack(alignment: .leading, spacing: 2) {
                    content()
                }
                .padding(10)
                .frame(width: 220, alignment: .leading)
                .background {
                    GlassSurface(cornerRadius: 16, showsHighlight: true) {
                        Color.clear
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Color.black.opacity(0.22), radius: 16, y: 8)
                .scaleEffect(1, anchor: .bottom)
                .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                .offset(y: 8)
            }
        }
        .background {
            if open {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            open = false
                        }
                    }
                    .ignoresSafeArea()
            }
        }
    }
}
