/// The colors that a cover gives to a page or to the player.
///
/// Text can lie on any of the fields, on the glow, and wherever they pass into each other. It is readable on all of
/// it, also through the gray that the system fills boxes with.
public struct CoverPalette: Hashable, Sendable {
    /// Behind everything.
    public let base: CoverColor
    /// Three areas of color that pass into the base and into each other.
    public let fields: [CoverColor]
    /// The cover behind the top of its page, `CoverSeeds.glowSide` colors in a row.
    public let glow: [CoverColor]
    /// Text that is less important. What is important stays black or white.
    public let secondary: CoverColor
    /// For what no text depends on, such as an arrow.
    public let tertiary: CoverColor
    /// Text, symbols, and lines that stand out.
    public let accent: CoverColor
    /// Behind white text. nil where the app's own color is the right one.
    public let fill: CoverColor?

    /// WCAG AA for text of any size, with a little room for rounding.
    static let textContrast = 4.6
    /// The accent of a cover without color: the app's own blue.
    static let blue = Oklch(CoverColor(red: 0x1F / 255, green: 0x6F / 255, blue: 0xEB / 255))
}

extension CoverPalette {
    /// The colors of the pages.
    /// - Parameter isDark: Whether the listener uses the dark appearance. The cover does not change that.
    public init(_ seeds: CoverSeeds, isDark: Bool) {
        let main = seeds.main
        var base = main
        if isDark {
            // A dark cover stays as deep as it is. A light one would become a gray veil, so it falls back to dark.
            let deep = main.lightness <= 0.45 ? main.lightness * 0.62 : 0.28 - (main.lightness - 0.45) * 0.2
            base.lightness = min(max(deep, 0.18), 0.26)
            base.chroma = min(main.chroma * 0.85, 0.09)
        } else {
            base.lightness = min(max(main.lightness + 0.25, 0.93), 0.965)
            base.chroma = min(main.chroma * 0.35, 0.04)
        }
        self.init(base: base, seeds: seeds, main: main, isDark: isDark)
    }

    /// The colors of Now Playing, which is always dark.
    /// - Parameter seeds: nil for what has no cover.
    public static func player(_ seeds: CoverSeeds?) -> Self {
        let seeds = seeds ?? CoverSeeds(main: blue, vivid: blue)
        // A white sleeve with a blue title makes the player blue.
        let main = seeds.main.chroma < CoverSeeds.grayChroma ? seeds.vivid ?? seeds.main : seeds.main
        let base = Oklch(
            lightness: min(max(main.lightness * 0.45, 0.17), 0.24), chroma: min(main.chroma * 0.9, 0.1), hue: main.hue
        )
        return Self(base: base, seeds: seeds, main: main, isDark: true)
    }

    private init(base: Oklch, seeds: CoverSeeds, main: Oklch, isDark: Bool) {
        let vivid = seeds.vivid ?? main
        func field(_ step: Double, _ color: Oklch, chroma: Double, hue: Double = 0) -> CoverColor {
            Oklch(lightness: base.lightness + step, chroma: chroma, hue: color.hue + hue).color
        }
        let fields = if isDark {
            [
                field(0.14, main, chroma: min(main.chroma * 1.4, 0.14)),
                field(0.13, vivid, chroma: min(vivid.chroma, 0.14)),
                field(0.08, main, chroma: min(main.chroma * 1.4, 0.12), hue: -40),
            ]
        } else {
            [
                field(-0.07, main, chroma: min(main.chroma, 0.09)),
                field(-0.06, vivid, chroma: min(vivid.chroma * 0.7, 0.09)),
                field(-0.03, main, chroma: min(main.chroma, 0.07), hue: -40),
            ]
        }
        let glow = seeds.glow.map { color in
            // Light and dark parts of the cover stay apart, but in the range of the fields.
            let step = isDark ? 0.14 * color.lightness : -0.08 * (1 - color.lightness)
            return Oklch(
                lightness: base.lightness + step, chroma: min(color.chroma * 1.3, isDark ? 0.13 : 0.09), hue: color.hue
            ).color
        }

        let hardest = Self.hardest(of: [base.color] + fields + glow, isDark: isDark)
        let direction = isDark ? Oklch.Direction.lighter : .darker
        let secondary = Oklch(
            lightness: isDark ? 0.8 : 0.48, chroma: min(base.chroma * (isDark ? 0.5 : 1), isDark ? 0.03 : 0.04),
            hue: base.hue
        ).readable(on: hardest, direction, contrast: Self.textContrast)

        // The app's blue is the accent of a gray cover. It gets as light or as dark as this page needs it.
        let accent = seeds.vivid ?? Self.blue
        let readable = Oklch(
            lightness: isDark ? max(accent.lightness, 0.72) : min(accent.lightness, 0.56),
            chroma: min(max(accent.chroma, 0.08), isDark ? 0.17 : 0.19), hue: accent.hue
        ).readable(on: hardest, direction, contrast: Self.textContrast)

        self.base = base.color
        self.fields = fields
        self.glow = glow
        self.secondary = secondary.color
        tertiary = base.color.covered(by: secondary.color, opacity: 0.6)
        self.accent = readable.color
        fill = seeds.vivid.map { color in
            // Not so dark that the button would sink into the page.
            Oklch(
                lightness: min(max(color.lightness, 0.5), 0.58), chroma: min(max(color.chroma, 0.08), 0.19),
                hue: color.hue
            ).readable(on: .white, .darker, contrast: Self.textContrast).color
        }
    }

    /// The color on which text is the hardest to read. No mix of these colors is harder: each part of a mix lies
    /// between the parts of what is mixed. Of two light colors, the mix can be darker than both.
    static func hardest(of colors: [CoverColor], isDark: Bool) -> CoverColor {
        let mix = colors.dropFirst().reduce(colors[0]) { $0.combined(with: $1, isDark ? max : min) }
        // The third of the four grays that the system fills boxes with.
        let gray = CoverColor(red: 118 / 255, green: 118 / 255, blue: 128 / 255)
        return mix.covered(by: gray, opacity: isDark ? 0.24 : 0.12)
    }
}
