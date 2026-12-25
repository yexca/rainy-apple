import Foundation

/// A color of the screen (sRGB), each part from 0 to 1.
public struct CoverColor: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    static let black = Self(red: 0, green: 0, blue: 0)
    static let white = Self(red: 1, green: 1, blue: 1)

    /// How much light it gives, by the definition of WCAG.
    var luminance: Double {
        0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
    }

    /// How far text and what is behind it are apart, by the definition of WCAG: from 1 to 21.
    func contrast(with other: Self) -> Double {
        let (one, two) = (luminance, other.luminance)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    /// What is seen when `other` lies on it, as gradients and layers mix.
    func covered(by other: Self, opacity: Double) -> Self {
        combined(with: other) { $0 + ($1 - $0) * opacity }
    }

    func combined(with other: Self, _ part: (Double, Double) -> Double) -> Self {
        Self(red: part(red, other.red), green: part(green, other.green), blue: part(blue, other.blue))
    }

    static func linear(_ part: Double) -> Double {
        part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }

    static func gamma(_ part: Double) -> Double {
        part <= 0.0031308 ? 12.92 * part : 1.055 * pow(part, 1 / 2.4) - 0.055
    }
}
