import Foundation

/// A color as the eye sees it (OKLCH). Colors with the same lightness look equally light, whatever their hue.
struct Oklch: Hashable, Sendable {
    /// From 0 to 1.
    var lightness: Double
    /// How colorful it is: 0 is gray, and a screen shows no more than about 0.3.
    var chroma: Double
    /// In degrees.
    var hue: Double
}

extension Oklch {
    init(_ lab: Oklab) {
        let hue = atan2(lab.b, lab.a) * 180 / .pi
        self.init(lightness: lab.lightness, chroma: hypot(lab.a, lab.b), hue: hue < 0 ? hue + 360 : hue)
    }

    init(_ color: CoverColor) { self.init(Oklab(color)) }

    /// What a screen can show of it: less colorful where it has to be, but as light and of the same hue.
    var color: CoverColor {
        let lightness = min(max(lightness, 0), 1)
        func linear(_ chroma: Double) -> (red: Double, green: Double, blue: Double) {
            let angle = hue * .pi / 180
            return Oklab(lightness: lightness, a: chroma * cos(angle), b: chroma * sin(angle)).linear
        }
        func fits(_ color: (red: Double, green: Double, blue: Double)) -> Bool {
            let tolerance = 1e-4
            return min(color.red, color.green, color.blue) >= -tolerance
                && max(color.red, color.green, color.blue) <= 1 + tolerance
        }
        var found = linear(chroma)
        if !fits(found) {
            var (low, high) = (0.0, chroma)
            for _ in 0..<20 {
                let middle = (low + high) / 2
                if fits(linear(middle)) { low = middle } else { high = middle }
            }
            found = linear(low)
        }
        func part(_ value: Double) -> Double { min(max(CoverColor.gamma(min(max(value, 0), 1)), 0), 1) }
        return CoverColor(red: part(found.red), green: part(found.green), blue: part(found.blue))
    }

    enum Direction: Double { case lighter = 1, darker = -1 }

    /// The first color in this direction that is far enough from what is behind it.
    func readable(on surface: CoverColor, _ direction: Direction, contrast: Double) -> Self {
        var found = self
        while found.color.contrast(with: surface) < contrast, (0...1).contains(found.lightness) {
            found.lightness += direction.rawValue * 0.005
        }
        found.lightness = min(max(found.lightness, 0), 1)
        return found
    }
}

/// The same with axes from green to red and from blue to yellow, where distances and means make sense.
struct Oklab: Hashable, Sendable {
    var lightness: Double
    var a: Double
    var b: Double
}

extension Oklab {
    init(_ color: CoverColor) {
        let red = CoverColor.linear(color.red)
        let green = CoverColor.linear(color.green)
        let blue = CoverColor.linear(color.blue)
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        self.init(
            lightness: 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
            a: 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
            b: 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
        )
    }

    /// The parts of the light (linear sRGB). Outside of 0 to 1 a screen cannot show them.
    var linear: (red: Double, green: Double, blue: Double) {
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.291485548 * b, 3)
        return (
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.707612701 * s
        )
    }

    func distance(to other: Self) -> Double {
        let (l, a, b) = (lightness - other.lightness, a - other.a, b - other.b)
        return (l * l + a * a + b * b).squareRoot()
    }
}

/// Colors that were added up, each with a weight.
struct ColorSum {
    private(set) var weight = 0.0
    private var sum = Oklab(lightness: 0, a: 0, b: 0)

    var mean: Oklab { Oklab(lightness: sum.lightness / weight, a: sum.a / weight, b: sum.b / weight) }

    mutating func add(_ color: Oklab, weight: Double) {
        self.weight += weight
        sum.lightness += color.lightness * weight
        sum.a += color.a * weight
        sum.b += color.b * weight
    }
}
