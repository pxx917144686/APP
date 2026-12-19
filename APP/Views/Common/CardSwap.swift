import SwiftUI

struct CardSwap<Item: Identifiable, Card: View>: View {
    let items: [Item]
    var cardSize: CGSize
    var stepX: CGFloat = 34
    var stepY: CGFloat = 26
    var stepZ: CGFloat = 70
    var perspective: CGFloat = 1000
    var skewDegrees: Double = 6
    var maxVisibleDepth: Int = 4
    var swapAnimation: Animation = .timingCurve(0.22, 1, 0.36, 1, duration: 0.6)
    var isAuto: Bool = false
    var autoInterval: TimeInterval = 7.5
    @ViewBuilder var content: (Item, Bool) -> Card
    var onSwap: ((Item) -> Void)? = nil

    @State private var order: [Item.ID] = []
    @State private var dragID: Item.ID?
    @State private var dragTranslation: CGSize = .zero
    @State private var dragBeganAt = Date()
    @State private var retiringID: Item.ID?

    var body: some View {
        let positions = slotPositionMap
        return ZStack {
            ForEach(items) { item in
                cardView(item, positions: positions)
            }
        }
        .offset(stackCenteringOffset)
        .frame(
            width: cardSize.width + CGFloat(maxVisibleDepth) * stepX,
            height: cardSize.height + CGFloat(maxVisibleDepth) * stepY
        )
        .animation(dragID == nil ? swapAnimation : nil, value: order)
        .onAppear {
            if order.isEmpty {
                order = items.map(\.id)
            }
        }
        .task(id: isAuto) {
            guard isAuto else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(max(1.5, autoInterval)))
                if !Task.isCancelled, dragID == nil {
                    advance()
                }
            }
        }
    }

    /// 槽位字典：order 变化时 O(n) 建表，避免每个 item 各扫一遍 order（O(n²)）。
    private var slotPositionMap: [Item.ID: Int] {
        var map: [Item.ID: Int] = [:]
        map.reserveCapacity(order.count)
        for (index, id) in order.enumerated() where map[id] == nil {
            map[id] = index
        }
        return map
    }

    private var stackCenteringOffset: CGSize {
        let depth = CGFloat(maxVisibleDepth)
        guard depth > 0 else { return .zero }
        let scale = perspective / (perspective + depth * stepZ)
        let left = -cardSize.width / 2
        let right = cardSize.width * scale / 2 + depth * stepX * scale
        let top = -cardSize.height * scale / 2 - depth * stepY * scale
        let bottom = cardSize.height / 2
        return CGSize(width: -(left + right) / 2, height: -(top + bottom) / 2)
    }

    private func slotIndex(of item: Item, positions: [Item.ID: Int]) -> Int {
        let raw = positions[item.id] ?? 0
        if item.id == retiringID, raw > maxVisibleDepth {
            return maxVisibleDepth
        }
        return raw
    }

    @ViewBuilder
    private func cardView(_ item: Item, positions: [Item.ID: Int]) -> some View {
        let index = slotIndex(of: item, positions: positions)
        if index <= maxVisibleDepth {
            visibleCard(item, index: index)
        } else {
            Color.clear
                .frame(width: cardSize.width, height: cardSize.height)
                .zIndex(Double(items.count - index))
        }
    }

    private func visibleCard(_ item: Item, index: Int) -> some View {
        let depth = CGFloat(index)
        let scale = perspective / (perspective + depth * stepZ)
        let dragging = dragID == item.id
        let dragDelta = dragging
            ? CGSize(width: rubber(dragTranslation.width), height: rubber(dragTranslation.height))
            : .zero
        let isRetiring = item.id == retiringID && index == maxVisibleDepth && order.last == item.id
        return content(item, index == 0)
            .frame(width: cardSize.width, height: cardSize.height)
            .scaleEffect(dragging ? 1 : scale)
            .offset(
                x: depth * stepX * scale + dragDelta.width,
                y: -depth * stepY * scale + dragDelta.height
            )
            .rotationEffect(.degrees(dragging ? rubber(dragTranslation.width) * 0.05 : 0))
            .modifier(CardSkewEffect(degrees: skewDegrees))
            .zIndex(isRetiring ? -1 : Double(items.count - index))
            .gesture(frontGesture(item))
            .onTapGesture {
                if index == 0 {
                    advance()
                }
            }
    }

    private func frontGesture(_ item: Item) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard order.first == item.id else { return }
                if dragID == nil {
                    // 垂直为主的滑动让位给列表滚动，
                    // 避免上下拉动页面经过卡堆时手势被卡片劫持导致滚动顿住
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    dragID = item.id
                    dragBeganAt = Date()
                }
                guard dragID == item.id else { return }
                dragTranslation = value.translation
            }
            .onEnded { value in
                guard dragID == item.id else { return }
                let far = (value.translation.width * value.translation.width
                    + value.translation.height * value.translation.height).squareRoot()
                let seconds = max(0.05, Date().timeIntervalSince(dragBeganAt))
                let speed = Double(far) / (seconds * 1000)
                dragID = nil
                dragTranslation = .zero
                if far > 70 || (speed > 0.6 && far > 24) {
                    advance()
                }
            }
    }

    private func advance() {
        guard order.count > 1 else { return }
        let first = order.removeFirst()
        retiringID = first
        order.append(first)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) {
            if retiringID == first {
                retiringID = nil
            }
        }
        if let next = items.first(where: { $0.id == order.first }) {
            onSwap?(next)
        }
    }

    private func rubber(_ distance: CGFloat) -> CGFloat {
        160 * CGFloat(tanh(Double(distance) / 160))
    }
}

private struct CardSkewEffect: GeometryEffect {
    var degrees: Double
    var animatableData: EmptyAnimatableData { EmptyAnimatableData() }

    func effectValue(size: CGSize) -> ProjectionTransform {
        var transform = CATransform3DIdentity
        transform.m12 = CGFloat(tan(degrees * .pi / 180))
        return ProjectionTransform(transform)
    }
}
