import SwiftUI

struct ViscousDropletBridge: View {
    let progress: CGFloat
    let idlePillWidth: CGFloat
    let mergedPillWidth: CGFloat
    let dropletSize: CGFloat
    let dropletGap: CGFloat
    let mergedSlot: CGFloat
    let height: CGFloat
    let tint: Color?
    var pullOffset: CGSize = .zero

    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var geometry: ViscousBridgeGeometry {
        ViscousBridgeGeometry(
            progress: progress,
            idlePillWidth: idlePillWidth,
            mergedPillWidth: mergedPillWidth,
            dropletSize: dropletSize,
            dropletGap: dropletGap,
            mergedSlot: mergedSlot,
            height: height,
            pullOffset: pullOffset
        )
    }

    private var bodyShape: ViscousBridgeShape {
        ViscousBridgeShape(
            progress: progress,
            idlePillWidth: idlePillWidth,
            mergedPillWidth: mergedPillWidth,
            dropletSize: dropletSize,
            dropletGap: dropletGap,
            mergedSlot: mergedSlot,
            height: height,
            pullOffset: pullOffset
        )
    }

    private var usesLiquidGlassBacking: Bool {
        tint == nil && themeManager.liquidGlassEnabled && !reduceTransparency
    }

    private var glowColor: Color {
        tint ?? Color.white
    }

    private var neckVisibility: CGFloat {
        let pull = hypot(pullOffset.width, pullOffset.height)
        let m = min(max(progress, 0), 1)
        let dragVisibility = viscousSmoothstep(1, GlassActionStyle.grabDeadZone, pull)
            * (1 - viscousSmoothstep(0.60, 0.90, m))
        return max(geometry.visibility, dragVisibility)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if tint != nil {
                sdfBridge
            } else {
                glassBridge
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .compositingGroup()
        .opacity(Double(neckVisibility))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var glassBridge: some View {
        ZStack(alignment: .topLeading) {
            bodyShape
                .fill(glowColor.opacity(0.16))
                .blur(radius: max(1.8, height * 0.075))
                .offset(y: height * 0.018)

            bridgeBody

            bodyShape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.34), location: 0),
                            .init(color: Color.white.opacity(0.07), location: 0.38),
                            .init(color: Color.clear, location: 0.58),
                            .init(color: Color.black.opacity(0.11), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            ViscousBridgeGlintShape(
                progress: progress,
                idlePillWidth: idlePillWidth,
                mergedPillWidth: mergedPillWidth,
                dropletSize: dropletSize,
                dropletGap: dropletGap,
                mergedSlot: mergedSlot,
                height: height,
                pullOffset: pullOffset
            )
            .stroke(
                Color.white.opacity(0.70),
                style: StrokeStyle(
                    lineWidth: max(0.9, height * 0.032),
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .blur(radius: 0.35)
            .clipShape(bodyShape)
        }
    }

    private var sdfBridge: some View {
        let g = geometry
        let centerDist = hypot(
            g.dropletCenter.x - g.pillCenter.x,
            g.dropletCenter.y - g.pillCenter.y
        )
        let gapOpen = max(0, centerDist - height)
        let closeness = 1 - min(1, gapOpen / 60)
        let tension = min(1, hypot(pullOffset.width, pullOffset.height) / max(GlassActionStyle.grabMax, 0.001))
        let relax = 1 - tension
        let k = 34 * (1 - 0.72 * tension) + 4
        let base = height * 0.5
        let pillRx = base * (1 + 0.30 * closeness * relax)
        let pillRy = base * (1 - 0.10 * closeness * relax)
        let dropRx = base * (1 + 0.42 * closeness * relax) * (1 + 0.30 * tension)
        let dropRy = base * (1 - 0.16 * closeness * relax) * (1 - 0.22 * tension)
        let dropAngle: Float = tension > 0.02 ? Float(atan2(pullOffset.height, pullOffset.width)) : 0
        return Color.clear
            .frame(width: mergedPillWidth, height: height)
            .colorEffect(
                ShaderLibrary.viscousNeck(
                    .float2(Float(mergedPillWidth), Float(height)),
                    .float2(Float(g.pillCenter.x), Float(g.pillCenter.y)),
                    .float(Float(pillRx)),
                    .float(Float(pillRy)),
                    .float2(Float(g.dropletCenter.x), Float(g.dropletCenter.y)),
                    .float(Float(dropRx)),
                    .float(Float(dropRy)),
                    .float(Float(dropAngle)),
                    .float(Float(k)),
                    .color(tint ?? .clear)
                )
            )
    }

    @ViewBuilder
    private var bridgeBody: some View {
        if let tint {
            bodyShape.fill(tint)
        } else if usesLiquidGlassBacking {
            bodyShape
                .fill(themeManager.glassMaterial)
                .overlay(bodyShape.fill(Color.white.opacity(0.10)))
        } else {
            bodyShape.fill(themeManager.surfaceSecondary)
        }
    }
}

private struct ViscousBridgeShape: Shape {
    var progress: CGFloat
    let idlePillWidth: CGFloat
    let mergedPillWidth: CGFloat
    let dropletSize: CGFloat
    let dropletGap: CGFloat
    let mergedSlot: CGFloat
    let height: CGFloat
    var pullOffset: CGSize = .zero

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(progress, AnimatablePair(pullOffset.width, pullOffset.height))
        }
        set {
            progress = newValue.first
            pullOffset = CGSize(width: newValue.second.first, height: newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        ViscousBridgeGeometry(
            progress: progress,
            idlePillWidth: idlePillWidth,
            mergedPillWidth: mergedPillWidth,
            dropletSize: dropletSize,
            dropletGap: dropletGap,
            mergedSlot: mergedSlot,
            height: height,
            pullOffset: pullOffset
        )
        .bodyPath
    }
}

private struct ViscousBridgeGlintShape: Shape {
    var progress: CGFloat
    let idlePillWidth: CGFloat
    let mergedPillWidth: CGFloat
    let dropletSize: CGFloat
    let dropletGap: CGFloat
    let mergedSlot: CGFloat
    let height: CGFloat
    var pullOffset: CGSize = .zero

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(progress, AnimatablePair(pullOffset.width, pullOffset.height))
        }
        set {
            progress = newValue.first
            pullOffset = CGSize(width: newValue.second.first, height: newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        ViscousBridgeGeometry(
            progress: progress,
            idlePillWidth: idlePillWidth,
            mergedPillWidth: mergedPillWidth,
            dropletSize: dropletSize,
            dropletGap: dropletGap,
            mergedSlot: mergedSlot,
            height: height,
            pullOffset: pullOffset
        )
        .topPath
    }
}

struct ViscousBridgeGeometry {
    let progress: CGFloat
    let idlePillWidth: CGFloat
    let mergedPillWidth: CGFloat
    let dropletSize: CGFloat
    let dropletGap: CGFloat
    let mergedSlot: CGFloat
    let height: CGFloat
    let pullOffset: CGSize

    private var m: CGFloat {
        viscousClamp(progress)
    }

    var pillWidth: CGFloat {
        viscousLerp(idlePillWidth, mergedPillWidth, m)
    }

    var totalWidth: CGFloat {
        viscousLerp(idlePillWidth + dropletGap + dropletSize, mergedPillWidth, m)
    }

    var dropletX: CGFloat {
        let apart = idlePillWidth + dropletGap
        let together = mergedPillWidth - mergedSlot * 0.5 - dropletSize * 0.5
        return viscousLerp(apart, together, m)
    }

    var visibility: CGFloat {
        viscousSmoothstep(0.02, 0.10, m)
            * (1 - viscousSmoothstep(0.70, 0.96, m))
    }

    private var neckRadius: CGFloat {
        let radius = height * 0.5
        let tension = min(1, pullDistance / GlassActionStyle.grabMax)
        if pullDistance > 0.01 {
            return viscousLerp(height * 0.085, height * 0.03, tension)
        }
        if centerDistance >= height {
            let gapOpen = centerDistance - height
            let closeness = 1 - min(1, gapOpen / max(dropletGap, 0.001))
            return viscousLerp(height * 0.028, height * 0.075, closeness)
        }
        let halfChord = centerDistance * 0.5
        let cusp = sqrt(max(0, radius * radius - halfChord * halfChord))
        return min(radius - height * 0.012, cusp + height * 0.075)
    }

    private var pullDistance: CGFloat {
        hypot(pullOffset.width, pullOffset.height)
    }

    var pillCenter: CGPoint {
        CGPoint(x: pillWidth - height * 0.5, y: height * 0.5)
    }

    var dropletCenter: CGPoint {
        CGPoint(
            x: dropletX + dropletSize * 0.5 + pullOffset.width,
            y: height * 0.5 + pullOffset.height
        )
    }

    private var centerDelta: CGPoint {
        CGPoint(x: dropletCenter.x - pillCenter.x, y: dropletCenter.y - pillCenter.y)
    }

    private var centerDistance: CGFloat {
        hypot(centerDelta.x, centerDelta.y)
    }

    private var hasUsableSpan: Bool {
        centerDelta.x > 0.5
    }

    private var junctionAngle: CGFloat {
        let radius = height * 0.5
        let preferred: CGFloat = 67 * .pi / 180
        let forNeck = asin(min(0.998, max(0, (neckRadius + height * 0.018) / radius)))
        let forSpan = acos(min(1, max(0, 0.92 * centerDistance / max(height, 0.001))))
        return min(1.55, max(preferred, forNeck, forSpan))
    }

    private struct Frame {
        let origin: CGPoint
        let dropletCenter: CGPoint
        let forward: CGPoint
        let normal: CGPoint
    }

    private struct AnchorPoints {
        let topLeft: CGPoint
        let topRight: CGPoint
        let topMid: CGPoint
        let bottomLeft: CGPoint
        let bottomRight: CGPoint
        let bottomMid: CGPoint
        let forward: CGPoint
        let normal: CGPoint
        let tangentRun: CGFloat
    }

    private var frame: Frame {
        let delta = centerDelta
        let distance = max(centerDistance, 0.001)
        let forward = CGPoint(x: delta.x / distance, y: delta.y / distance)
        return Frame(
            origin: pillCenter,
            dropletCenter: dropletCenter,
            forward: forward,
            normal: CGPoint(x: -forward.y, y: forward.x)
        )
    }

    private var anchorPoints: AnchorPoints {
        let f = frame
        let radius = height * 0.5
        let theta = junctionAngle
        let cosTheta = cos(theta)
        let sinTheta = sin(theta)
        let axial = cosTheta * radius
        let lateral = sinTheta * radius
        let topLeft = CGPoint(
            x: f.origin.x + f.forward.x * axial - f.normal.x * lateral,
            y: f.origin.y + f.forward.y * axial - f.normal.y * lateral
        )
        let topRight = CGPoint(
            x: f.dropletCenter.x - f.forward.x * axial - f.normal.x * lateral,
            y: f.dropletCenter.y - f.forward.y * axial - f.normal.y * lateral
        )
        let midpoint = CGPoint(
            x: (f.origin.x + f.dropletCenter.x) * 0.5,
            y: (f.origin.y + f.dropletCenter.y) * 0.5
        )
        return AnchorPoints(
            topLeft: topLeft,
            topRight: topRight,
            topMid: CGPoint(
                x: midpoint.x - f.normal.x * neckRadius,
                y: midpoint.y - f.normal.y * neckRadius
            ),
            bottomLeft: CGPoint(
                x: topLeft.x + f.normal.x * lateral * 2,
                y: topLeft.y + f.normal.y * lateral * 2
            ),
            bottomRight: CGPoint(
                x: topRight.x + f.normal.x * lateral * 2,
                y: topRight.y + f.normal.y * lateral * 2
            ),
            bottomMid: CGPoint(
                x: midpoint.x + f.normal.x * neckRadius,
                y: midpoint.y + f.normal.y * neckRadius
            ),
            forward: f.forward,
            normal: f.normal,
            tangentRun: cosTheta / max(sinTheta, 0.001)
        )
    }

    private func controlPoint(_ base: CGPoint, _ anchors: AnchorPoints, along: CGFloat, normal: CGFloat) -> CGPoint {
        CGPoint(
            x: base.x + anchors.forward.x * along + anchors.normal.x * normal,
            y: base.y + anchors.forward.y * along + anchors.normal.y * normal
        )
    }

    private func halfSpan(for anchors: AnchorPoints) -> CGFloat {
        max(0, (anchors.topMid.x - anchors.topLeft.x) * anchors.forward.x
            + (anchors.topMid.y - anchors.topLeft.y) * anchors.forward.y)
    }

    var topPath: Path {
        guard hasUsableSpan else { return Path() }
        let p = anchorPoints
        let span = halfSpan(for: p)
        let handle = span * 0.42
        let midHandle = span * 0.36

        var path = Path()
        path.move(to: p.topLeft)
        path.addCurve(
            to: p.topMid,
            control1: controlPoint(p.topLeft, p, along: handle, normal: handle * p.tangentRun),
            control2: controlPoint(p.topMid, p, along: -midHandle, normal: 0)
        )
        path.addCurve(
            to: p.topRight,
            control1: controlPoint(p.topMid, p, along: midHandle, normal: 0),
            control2: controlPoint(p.topRight, p, along: -handle, normal: handle * p.tangentRun)
        )
        return path
    }

    var bodyPath: Path {
        guard hasUsableSpan else { return Path() }
        let p = anchorPoints
        let span = halfSpan(for: p)
        let handle = span * 0.42
        let midHandle = span * 0.36

        var path = Path()
        path.move(to: p.topLeft)
        path.addCurve(
            to: p.topMid,
            control1: controlPoint(p.topLeft, p, along: handle, normal: handle * p.tangentRun),
            control2: controlPoint(p.topMid, p, along: -midHandle, normal: 0)
        )
        path.addCurve(
            to: p.topRight,
            control1: controlPoint(p.topMid, p, along: midHandle, normal: 0),
            control2: controlPoint(p.topRight, p, along: -handle, normal: handle * p.tangentRun)
        )
        path.addLine(to: p.bottomRight)
        path.addCurve(
            to: p.bottomMid,
            control1: controlPoint(p.bottomRight, p, along: -handle, normal: -handle * p.tangentRun),
            control2: controlPoint(p.bottomMid, p, along: midHandle, normal: 0)
        )
        path.addCurve(
            to: p.bottomLeft,
            control1: controlPoint(p.bottomMid, p, along: -midHandle, normal: 0),
            control2: controlPoint(p.bottomLeft, p, along: handle, normal: -handle * p.tangentRun)
        )
        path.closeSubpath()
        return path
    }
}

private func viscousClamp(_ value: CGFloat) -> CGFloat {
    min(max(value, 0), 1)
}

private func viscousLerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

private func viscousSmoothstep(_ lower: CGFloat, _ upper: CGFloat, _ value: CGFloat) -> CGFloat {
    let t = viscousClamp((value - lower) / max(upper - lower, 0.0001))
    return t * t * (3 - 2 * t)
}
