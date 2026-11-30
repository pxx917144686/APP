import CoreGraphics
import UIKit

struct RGBAColor {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
    var alpha: CGFloat

    static let clear = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0)

    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(_ color: UIColor) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            self.init(red: r, green: g, blue: b, alpha: a)
        } else {
            let converted = UIColor(cgColor: color.cgColor)
            converted.getRed(&r, green: &g, blue: &b, alpha: &a)
            self.init(red: r, green: g, blue: b, alpha: a)
        }
    }

    func cgColor(alpha multiplier: CGFloat = 1) -> CGColor {
        CGColor(
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            components: [red, green, blue, max(0, min(1, alpha * multiplier))]
        ) ?? UIColor(red: red, green: green, blue: blue, alpha: alpha).cgColor
    }

    func mixed(with other: RGBAColor, amount: CGFloat) -> RGBAColor {
        let t = max(0, min(1, amount))
        return RGBAColor(
            red: red + (other.red - red) * t,
            green: green + (other.green - green) * t,
            blue: blue + (other.blue - blue) * t,
            alpha: alpha + (other.alpha - alpha) * t
        )
    }
}
