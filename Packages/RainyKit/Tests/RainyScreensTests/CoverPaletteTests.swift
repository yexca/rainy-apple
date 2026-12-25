import Testing
@testable import RainyScreens

/// Text is readable on whatever a cover puts behind it.
struct CoverPaletteTests {
    private static let atLeast = 4.5

    /// The same numbers in each run, so that a cover that fails does it again.
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    private static func color(_ dice: inout Dice) -> Oklch {
        // The colors of the screen, and as often the ones at its limits.
        func part() -> Double {
            Bool.random(using: &dice) ? .random(in: 0...1, using: &dice) : Bool.random(using: &dice) ? 1 : 0
        }
        return Oklch(CoverColor(red: part(), green: part(), blue: part()))
    }

    private static func seeds(_ dice: inout Dice) -> CoverSeeds {
        let vivid = color(&dice)
        let glow = (0..<16).map { _ in color(&dice) }
        return CoverSeeds(main: color(&dice), vivid: vivid.chroma < CoverSeeds.grayChroma ? nil : vivid, glow: glow)
    }

    /// What can be behind text: the colors, and their mixes where they pass into each other.
    private static func surfaces(of palette: CoverPalette, _ dice: inout Dice) -> [CoverColor] {
        let colors = [palette.base] + palette.fields + palette.glow
        return colors + (0..<24).map { _ in
            (0..<4).reduce(palette.base) { mix, _ in
                mix.covered(by: colors.randomElement(using: &dice)!, opacity: .random(in: 0...1, using: &dice))
            }
        }
    }

    private static func check(_ palette: CoverPalette, isDark: Bool, _ dice: inout Dice, _ seeds: CoverSeeds?) {
        let primary = isDark ? CoverColor.white : .black
        // The boxes of the system: the third and the fourth of its grays.
        let gray = CoverColor(red: 118 / 255, green: 118 / 255, blue: 128 / 255)
        for surface in surfaces(of: palette, &dice) {
            for surface in [surface, surface.covered(by: gray, opacity: isDark ? 0.24 : 0.12)] {
                for text in [primary, palette.secondary, palette.accent] where text.contrast(with: surface) < atLeast {
                    let contrast = text.contrast(with: surface)
                    Issue.record("\(contrast): \(text) on \(surface) of \(String(describing: seeds))")
                }
            }
        }
        if let fill = palette.fill, CoverColor.white.contrast(with: fill) < atLeast {
            Issue.record("White on \(fill) of \(String(describing: seeds))")
        }
    }

    @Test(arguments: [true, false], 0..<4)
    func textIsReadableOnEveryPage(isDark: Bool, part: Int) {
        var dice = Dice(state: UInt64(part))
        for _ in 0..<1500 {
            let seeds = Self.seeds(&dice)
            Self.check(CoverPalette(seeds, isDark: isDark), isDark: isDark, &dice, seeds)
        }
    }

    @Test(arguments: 0..<4)
    func textIsReadableInThePlayer(part: Int) {
        var dice = Dice(state: UInt64(100 + part))
        for _ in 0..<1500 {
            let seeds = Self.seeds(&dice)
            Self.check(.player(seeds), isDark: true, &dice, seeds)
        }
    }

    @Test func thePlayerHasColorsWithoutACover() {
        var dice = Dice(state: 7)
        Self.check(.player(nil), isDark: true, &dice, nil)
        #expect(Oklch(CoverPalette.player(nil).base).chroma > CoverSeeds.grayChroma)
    }

    @Test func theMixOfTwoLightColorsCanBeDarkerThanBoth() {
        let (red, cyan) = (CoverColor(red: 1, green: 0.6, blue: 0.6), CoverColor(red: 0.5, green: 0.82, blue: 0.82))
        let mix = red.covered(by: cyan, opacity: 0.5)
        #expect(mix.luminance < min(red.luminance, cyan.luminance) + 0.02)
        let hardest = CoverPalette.hardest(of: [red, cyan], isDark: false)
        #expect(hardest.luminance < mix.luminance)
    }

    // MARK: The rules for the colors

    private let vivid = CoverSeeds(
        main: Oklch(lightness: 0.4, chroma: 0.15, hue: 30), vivid: Oklch(lightness: 0.7, chroma: 0.18, hue: 140)
    )

    @Test func theAppearanceDecidesBetweenDeepAndPale() {
        for main in [0.0, 0.3, 0.6, 1] {
            let seeds = CoverSeeds(main: Oklch(lightness: main, chroma: 0.05, hue: 200), vivid: nil)
            #expect(Oklch(CoverPalette(seeds, isDark: true).base).lightness < 0.3)
            #expect(Oklch(CoverPalette(seeds, isDark: false).base).lightness > 0.9)
        }
    }

    @Test(arguments: [true, false])
    func thePageHasTheHueOfTheCoverAndTheAccentTheVividOne(isDark: Bool) throws {
        let palette = CoverPalette(vivid, isDark: isDark)
        #expect(abs(Oklch(palette.base).hue - 30) < 3)
        #expect(abs(Oklch(palette.fields[1]).hue - 140) < 3)
        #expect(abs(Oklch(palette.accent).hue - 140) < 3)
        #expect(abs(Oklch(try #require(palette.fill)).hue - 140) < 3)
    }

    @Test(arguments: [true, false])
    func aGrayCoverKeepsTheBlueOfTheApp(isDark: Bool) {
        let gray = CoverSeeds(main: Oklch(lightness: 0.5, chroma: 0, hue: 0), vivid: nil)
        let palette = CoverPalette(gray, isDark: isDark)
        #expect(palette.fill == nil)
        #expect(abs(Oklch(palette.accent).hue - CoverPalette.blue.hue) < 3)
        #expect(([palette.base] + palette.fields).allSatisfy { Oklch($0).chroma < 0.001 })
    }

    @Test func aGrayCoverWithATitleInColorMakesThePlayerColorful() {
        let seeds = CoverSeeds(main: Oklch(lightness: 0.95, chroma: 0, hue: 0), vivid: vivid.vivid)
        #expect(abs(Oklch(CoverPalette.player(seeds).base).hue - 140) < 3)
    }

    @Test func aColorThatNoScreenShowsLosesOnlyItsChroma() {
        let color = Oklch(Oklch(lightness: 0.6, chroma: 0.4, hue: 200).color)
        #expect(abs(color.lightness - 0.6) < 0.01)
        #expect(abs(color.hue - 200) < 2)
        #expect(color.chroma < 0.2)
    }
}
