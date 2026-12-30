import SwiftUI
import UIKit


enum GlassRecipeMaterial: Equatable {
    case regular
    case clear
    case lens
    case knob
    case thumb
}

struct GlassOpticsRecipe {
    var innerAmount: CGFloat
    var innerHeight: CGFloat
    var outerAmount: CGFloat
    var outerHeight: CGFloat
    var outerOpacity: CGFloat

    var blur: CGFloat
    var blurDepth: CGFloat
    var blurAt0: CGFloat
    var blurAt1: CGFloat
    var blurAt2: CGFloat
    var blurAt3: CGFloat

    var faceWhite: CGFloat
    var faceBlack: CGFloat
    var faceSaturation: CGFloat
    var maxLuma: CGFloat

    var ringWidth: CGFloat
    var ringBlur: CGFloat
    var ringOffset: CGFloat
    var ringOpacity: CGFloat
    var ringMask: CGFloat

    var shadowOpacity: CGFloat
    var shadowRadius: CGFloat
    var shadowOffset: CGFloat
    var shadowAlpha: CGFloat

    var rimAmount: CGFloat
    var rimHeight: CGFloat
    var rimSpread: CGFloat
    var rimOffset: CGFloat
    var rimBias: CGFloat
    var highlight: CGFloat
    var highlightSpread: CGFloat
    var highlightSaturation: CGFloat
    var highlightGain: CGFloat
    var highlightLift: CGFloat

    var tintAmount: CGFloat = 0
}

extension GlassOpticsRecipe {
    private static let pi = CGFloat.pi

    private static let none = GlassOpticsRecipe(
        innerAmount: 0,
        innerHeight: 1,
        outerAmount: 0,
        outerHeight: 1,
        outerOpacity: 0,
        blur: 0,
        blurDepth: -10,
        blurAt0: 1,
        blurAt1: 1,
        blurAt2: 1,
        blurAt3: 1,
        faceWhite: 1,
        faceBlack: 0,
        faceSaturation: 1,
        maxLuma: 1,
        ringWidth: 0,
        ringBlur: 1,
        ringOffset: 0,
        ringOpacity: 0,
        ringMask: 1,
        shadowOpacity: 0,
        shadowRadius: 1,
        shadowOffset: 8,
        shadowAlpha: 1,
        rimAmount: 0.4,
        rimHeight: 0,
        rimSpread: 5 * pi / 12,
        rimOffset: 0,
        rimBias: 0,
        highlight: 0,
        highlightSpread: 80 * pi / 180,
        highlightSaturation: 1.1765,
        highlightGain: 0.9118,
        highlightLift: 0.1471
    )

    static func make(material: GlassRecipeMaterial,
                     side: CGFloat,
                     dark: Bool,
                     pixelRatio: CGFloat) -> GlassOpticsRecipe {
        switch material {
        case .regular:
            return regular(side: side, dark: dark, pixelRatio: pixelRatio)
        case .clear:
            return clear(side: side, pixelRatio: pixelRatio)
        case .lens:
            return lifted(side: side, kind: .lens, dark: dark, pixelRatio: pixelRatio)
        case .knob:
            return lifted(side: side, kind: .knob, dark: dark, pixelRatio: pixelRatio)
        case .thumb:
            return lifted(side: side, kind: .thumb, dark: dark, pixelRatio: pixelRatio)
        }
    }

    private static func rim(_ pixelRatio: CGFloat) -> (height: CGFloat, offset: CGFloat, bias: CGFloat) {
        let pixel = 1 / max(pixelRatio, 1)
        return pixel < 0.5
            ? (1.6 * pixel, -1.6 * pixel, -0.3)
            : (pixel, -pixel, -0.25)
    }

    private static func highlightSpread(_ side: CGFloat) -> CGFloat {
        let t = min(1, max(0, (side - 96) / 96))
        return 80 * pi / 180 + (pi / 2 - 80 * pi / 180) * t
    }

    private static func regular(side: CGFloat, dark: Bool, pixelRatio: CGFloat) -> GlassOpticsRecipe {
        var recipe = none
        let large = min(1, max(0, (side - 64) / 96))
        let hairline = rim(pixelRatio)
        recipe.rimHeight = hairline.height
        recipe.rimOffset = hairline.offset
        recipe.rimBias = hairline.bias
        recipe.innerAmount = -min(side / 2, 60)
        recipe.innerHeight = min(side / 4, 20)
        recipe.outerAmount = max(16, side / 4)
        recipe.outerHeight = max(16, side / 5)
        recipe.outerOpacity = 0.6
        recipe.blur = 5
        recipe.blurDepth = -side / 2
        recipe.blurAt0 = 0.8 * large
        recipe.blurAt1 = 0.4 * large
        recipe.blurAt2 = 0.5
        recipe.blurAt3 = 1
        recipe.faceWhite = dark ? 1.125 : 1.03
        recipe.faceBlack = dark ? 0.125 : 0.4
        recipe.faceSaturation = dark ? 1.3 : 1.2
        recipe.maxLuma = dark ? max(0.35, 0.6 * (1 - large)) : 0.94
        recipe.ringWidth = 4
        recipe.ringBlur = 5
        recipe.ringOffset = 8
        recipe.ringOpacity = 0.06
        recipe.ringMask = 1
        recipe.shadowOpacity = 0.04 + ((dark ? 0.6 : 0.4) - 0.04) * large
        recipe.shadowRadius = 4 + (24 - 4) * large
        recipe.shadowAlpha = 0.3
        recipe.rimSpread = dark ? 5 * pi / 12 : 106 * pi / 180
        recipe.highlight = 1
        recipe.highlightSpread = highlightSpread(side)
        return recipe
    }

    private static func clear(side: CGFloat, pixelRatio: CGFloat) -> GlassOpticsRecipe {
        var recipe = none
        let hairline = rim(pixelRatio)
        recipe.rimHeight = hairline.height
        recipe.rimOffset = hairline.offset
        recipe.rimBias = hairline.bias
        recipe.innerAmount = -min(0.65 * side, 60)
        recipe.innerHeight = min(0.36 * side, 20)
        recipe.outerAmount = 0.2 * side
        recipe.outerHeight = 0.125 * side
        recipe.blur = 0.75
        recipe.blurDepth = -side / 2
        recipe.blurAt0 = 1
        recipe.blurAt1 = 0.5
        recipe.blurAt2 = 0.5
        recipe.blurAt3 = 1
        recipe.faceWhite = 1.08
        recipe.faceBlack = 0.125
        recipe.faceSaturation = 1.06
        recipe.ringMask = 0
        recipe.shadowAlpha = 0.1
        recipe.highlight = 1
        recipe.highlightSpread = highlightSpread(side)
        recipe.highlightSaturation = 1.3333
        recipe.highlightGain = 1.2667
        recipe.highlightLift = 0.2
        return recipe
    }

    private enum LiftedKind { case lens, knob, thumb }

    private static func lifted(side: CGFloat, kind: LiftedKind, dark: Bool, pixelRatio: CGFloat) -> GlassOpticsRecipe {
        var recipe = none
        let knob = kind != .lens
        recipe.innerAmount = -min((knob ? 0.3 : 0.15) * side, 60)
        recipe.innerHeight = min((knob ? 0.18 : 0.1) * side, 20)
        recipe.faceBlack = knob ? 0.1 : 0
        recipe.ringWidth = 4
        recipe.ringBlur = 3
        recipe.ringOffset = 8
        recipe.ringOpacity = knob ? (dark ? 0.4 : 0.15) : 0.1
        recipe.ringMask = 0
        recipe.shadowOpacity = knob ? 0.0018 : 0.001
        recipe.shadowRadius = 8
        recipe.shadowOffset = 7
        recipe.rimAmount = 0.5
        recipe.rimHeight = 1
        recipe.rimSpread = 2 * pi / 3
        recipe.rimOffset = -2 / max(pixelRatio, 1)
        recipe.rimBias = rim(pixelRatio).bias
        recipe.highlight = 1
        recipe.highlightSpread = highlightSpread(side)
        return recipe
    }
}


private struct GlassRecipeEffectModifier: ViewModifier {
    let material: GlassRecipeMaterial
    let cornerRadius: CGFloat
    let intensity: Double
    let capsule: Bool
    let showsRim: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        let scale = max(displayScale, 1)
        let side = min(size.width, size.height)
        let radius = capsule ? side / 2 : cornerRadius
        let recipe = GlassOpticsRecipe.make(
            material: material,
            side: side > 0 ? side : 44,
            dark: colorScheme == .dark,
            pixelRatio: scale
        )
        content
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { size = proxy.size }
                        .onChange(of: proxy.size) { _, new in size = new }
                }
            }
            .colorEffect(
                ShaderLibrary.glassRecipeSurface(
                    .float2(Float(max(size.width, 1)), Float(max(size.height, 1))),
                    .float(Float(radius)),
                    .float(Float(1 / scale)),
                    .float4(
                        showsRim ? Float(recipe.rimAmount) : 0,
                        showsRim ? Float(recipe.rimHeight) : 0,
                        Float(recipe.rimSpread),
                        Float(recipe.rimOffset)
                    ),
                    .float4(
                        Float(recipe.highlight),
                        Float(recipe.highlightSpread),
                        Float(recipe.highlightSaturation),
                        Float(recipe.highlightGain)
                    ),
                    .float4(
                        Float(recipe.highlightLift),
                        Float(recipe.rimBias),
                        Float(intensity),
                        colorScheme == .dark ? 1 : 0
                    ),
                    .float4(
                        Float(recipe.ringOpacity),
                        Float(recipe.ringWidth),
                        Float(recipe.ringBlur),
                        Float(recipe.ringOffset)
                    ),
                    .float4(Float(recipe.tintAmount), 1, 1, 0)
                )
            )
    }
}

extension View {
    @ViewBuilder
    func glassRecipeEffect(_ material: GlassRecipeMaterial?,
                           cornerRadius: CGFloat,
                           intensity: Double = 1,
                           capsule: Bool = false,
                           showsRim: Bool = true) -> some View {
        if let material, intensity > 0.01 {
            modifier(GlassRecipeEffectModifier(
                material: material,
                cornerRadius: cornerRadius,
                intensity: intensity,
                capsule: capsule,
                showsRim: showsRim
            ))
        } else {
            self
        }
    }
}
