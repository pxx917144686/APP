import UIKit

struct IslandGenieUniforms {
    var frame = SIMD4<Float>(1, 1, 1, 1)
    var base = SIMD4<Float>()
    var content = SIMD4<Float>(0, 0, 0, -10_000)
    var funnel = SIMD4<Float>()
    var island = SIMD4<Float>()
    var effect = SIMD4<Float>()
    var shade = SIMD4<Float>()
    var texture = SIMD4<Float>(1, 1, 90, 14)
    var aura = SIMD4<Float>()
    var ripple = SIMD4<Float>()
    var wave = SIMD4<Float>()
    var light = SIMD4<Float>()
    var shadow = SIMD4<Float>(26, 0, 14, 0)
}

struct IslandGenieCardFrame {
    var center: CGPoint
    var size: CGSize
    var cornerRadius: CGFloat
    var contentScale: CGFloat = 1
    var shadeTop: CGFloat = 0
    var shadeBottom: CGFloat = 0
    var shadowOpacity: CGFloat = 0.18
    var alpha: CGFloat = 1
}

struct IslandGenieConfig {
    var absorbProgress: CGFloat = 0.97
    var engageEnd: CGFloat = 0.06
    var formEnd: CGFloat = 0.18
    var funnelLength: CGFloat = 0.65
    var funnelFollow: CGFloat = 0.85
    var neckRatio: CGFloat = 0.65
    var topLead: CGFloat = 1
    var bottomLag: CGFloat = 1.6
    var stretch: CGFloat = 0.3
    var baseShrink: CGFloat = 0.8
    var shrinkStart: CGFloat = 0.2
    var contactReach: CGFloat = 120
    var gooMin: CGFloat = 6
    var gooMax: CGFloat = 22
    var gooEnd: CGFloat = 30
    var fillStart: CGFloat = 0.7
    var fillAmount: CGFloat = 1
    var blurMax: CGFloat = 2.2
    var blurReach: CGFloat = 90
    var meltSoftness: CGFloat = 26
    var darkStart: CGFloat = 0.8
    var darkEnd: CGFloat = 0.88
    var swellWidth: CGFloat = 0.06
    var swellHeight: CGFloat = 0.05
    var gulpWidth: CGFloat = 0.08
    var gulpHeight: CGFloat = 0.1
    var sinkScaleLimit: CGFloat = 0.08
    var glowReach: CGFloat = 10
    var auraGlow: CGFloat = 0.55

    static let standard = IslandGenieConfig()
}

enum IslandGenieMath {
    static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }

    static func lerp(_ from: CGFloat, _ to: CGFloat, _ amount: CGFloat) -> CGFloat {
        from + (to - from) * amount
    }

    static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ value: CGFloat) -> CGFloat {
        let t = clamp((value - edge0) / (edge1 - edge0), 0, 1)
        return t * t * (3 - 2 * t)
    }

    static func ramp(_ start: CGFloat, _ end: CGFloat, _ value: CGFloat) -> CGFloat {
        let lower = min(start, end)
        return smoothstep(lower, max(max(start, end), lower + 0.0001), value)
    }
}

struct IslandGenieState {
    var uniforms: IslandGenieUniforms
    var region: CGRect
}

enum IslandGenieStateBuilder {
    static let regionPadding: CGFloat = 16 + 28 * 3

    static func state(
        config c: IslandGenieConfig,
        base: IslandGenieCardFrame?,
        lift: CGFloat,
        drift: CGFloat,
        travel: CGFloat,
        island: CGRect,
        gulp: CGFloat,
        presence: CGFloat,
        time: CGFloat,
        viewSize: CGSize,
        pixelScale: CGFloat,
        textureSize: CGSize,
        overlayAlpha: CGFloat,
        tint: SIMD4<Float>
    ) -> IslandGenieState {
        typealias M = IslandGenieMath
        let progress: CGFloat = base == nil ? 1 : M.clamp(-lift / max(travel, 1), 0, 1)
        let engage = M.ramp(0, c.engageEnd, progress)
        var contact: CGFloat = 0
        var top: CGFloat = -10_000
        if let base {
            let sink = max(lift, 0)
            let sinkScale = 1 - min(sink / 1500, c.sinkScaleLimit)
            let restTop = base.center.y + sink * 0.5 - base.size.height * sinkScale / 2
            top = restTop - c.topLead * progress * travel
            contact = (1 - M.ramp(0, c.contactReach, top - island.maxY)) * engage
        }
        let ending: CGFloat = base == nil ? 0 : M.clamp(progress / max(c.absorbProgress, 0.01), 0, 1)
        let swallow = M.smoothstep(min(c.fillStart, 0.99), 1, ending)
        let fill = c.fillAmount * swallow
        let swell = contact * (1 - swallow)
        let fullness = gulp + fill
        let islandHalfWidth = island.width / 2 * (1 + c.swellWidth * swell + c.gulpWidth * fullness)
        let islandHalfHeight = island.height / 2 * (1 + c.swellHeight * swell + c.gulpHeight * fullness)
        let islandCenter = CGPoint(x: island.midX, y: island.minY + islandHalfHeight - gulp)

        var uniforms = IslandGenieUniforms()
        uniforms.island = SIMD4<Float>(
            Float(islandCenter.x),
            Float(islandCenter.y),
            Float(islandHalfWidth),
            Float(islandHalfHeight)
        )
        uniforms.texture = SIMD4<Float>(
            Float(max(textureSize.width, 1)),
            Float(max(textureSize.height, 1)),
            Float(c.blurReach),
            Float(c.glowReach)
        )
        uniforms.aura = SIMD4<Float>(Float(c.auraGlow), Float(time), Float(overlayAlpha), 0)
        uniforms.light = tint

        let islandRegion = CGRect(
            x: islandCenter.x - islandHalfWidth,
            y: islandCenter.y - islandHalfHeight,
            width: islandHalfWidth * 2,
            height: islandHalfHeight * 2
        ).insetBy(dx: -regionPadding, dy: -regionPadding)

        guard let base else {
            uniforms.frame = SIMD4<Float>(Float(viewSize.width), Float(viewSize.height), Float(pixelScale), 0)
            uniforms.base = SIMD4<Float>(Float(islandCenter.x), 0, 0, 0)
            uniforms.content = SIMD4<Float>(-10_000, -10_000, 0, -10_000)
            uniforms.funnel = SIMD4<Float>(Float(islandCenter.y), Float(islandHalfWidth), 0, 1)
            uniforms.effect = SIMD4<Float>(0, 0, 1, 0)
            uniforms.shade = SIMD4<Float>(0, 0, 0, Float(presence))
            return IslandGenieState(uniforms: uniforms, region: islandRegion)
        }

        let sink = max(lift, 0)
        let sinkScale = 1 - min(sink / 1500, c.sinkScaleLimit)
        let restHeight = base.size.height * sinkScale
        let restBottom = base.center.y + sink * 0.5 + restHeight / 2
        let wideCenterX = base.center.x + drift
        let form = M.ramp(0, c.formEnd, progress)
        let mouthY = islandCenter.y
        let clipY = islandCenter.y + islandHalfHeight * M.lerp(1, 0.4, form)
        let neckHalf = islandHalfWidth * c.neckRatio
        let shrink = M.clamp(c.baseShrink, 0, 1)
        let narrowing = shrink * M.smoothstep(min(c.shrinkStart, 0.99), 1, ending) + (1 - shrink) * swallow
        let wideHalf = M.lerp(base.size.width * sinkScale / 2, neckHalf, narrowing)
        let rounding = M.smoothstep(max(c.fillStart - 0.15, 0), 1, ending)
        let radius = M.lerp(base.cornerRadius * sinkScale, max(neckHalf, wideHalf), rounding)
        let bottom = max(M.lerp(restBottom, mouthY, pow(ending, max(c.bottomLag, 0.1))), top + 1)
        let funnelBase = M.lerp(restBottom, bottom, M.clamp(c.funnelFollow, 0, 1))
        let curveLength = max((funnelBase - mouthY) * M.clamp(c.funnelLength, 0.1, 1), 1)
        let stretch = M.clamp(c.stretch, 0, 0.9) * form
        let contactGoo = M.lerp(c.gooMin, c.gooMax, contact) * engage
        let dropGoo = c.gooEnd * M.smoothstep(max(c.fillStart - 0.2, 0), c.fillStart + 0.1, ending)
        let goo = (contactGoo + dropGoo) * (1 - M.smoothstep(0.96, 1, ending))
        let darkness = M.ramp(c.darkStart, c.darkEnd, progress)
        let shadow = base.shadowOpacity * base.alpha * (1 - M.smoothstep(0, 0.35, progress))

        uniforms.frame = SIMD4<Float>(Float(viewSize.width), Float(viewSize.height), Float(pixelScale), Float(base.alpha))
        uniforms.base = SIMD4<Float>(Float(wideCenterX), Float(funnelBase), Float(wideHalf), Float(radius))
        uniforms.content = SIMD4<Float>(Float(top), Float(bottom), Float(stretch), Float(clipY))
        uniforms.funnel = SIMD4<Float>(Float(mouthY), Float(neckHalf), Float(form), Float(curveLength))
        uniforms.effect = SIMD4<Float>(Float(goo), Float(c.blurMax * contact), Float(c.meltSoftness), Float(darkness))
        uniforms.shade = SIMD4<Float>(Float(base.shadeTop), Float(contact), Float(shadow), Float(presence))

        let left = min(wideCenterX - wideHalf, islandCenter.x - islandHalfWidth)
        let right = max(wideCenterX + wideHalf, islandCenter.x + islandHalfWidth)
        let regionTop = min(max(top, clipY) - radius, islandCenter.y - islandHalfHeight)
        let cardRegion = CGRect(
            x: left,
            y: regionTop,
            width: right - left,
            height: max(bottom - regionTop, 1)
        ).insetBy(dx: -regionPadding, dy: -regionPadding)

        return IslandGenieState(uniforms: uniforms, region: cardRegion.union(islandRegion))
    }
}
