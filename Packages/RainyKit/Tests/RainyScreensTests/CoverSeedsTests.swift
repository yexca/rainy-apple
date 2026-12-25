import Testing
@testable import RainyScreens

struct CoverSeedsTests {
    /// A square picture, painted pixel by pixel.
    private func cover(side: Int = 48, _ paint: (_ x: Int, _ y: Int) -> [UInt8]) -> CoverSeeds? {
        CoverSeeds(pixels: (0..<side * side).flatMap { paint($0 % side, $0 / side) }, width: side)
    }

    private let blue: [UInt8] = [20, 40, 160, 255]
    private let red: [UInt8] = [220, 30, 40, 255]

    private func hue(of color: [UInt8]) -> Double {
        Oklch(CoverColor(red: Double(color[0]) / 255, green: Double(color[1]) / 255, blue: Double(color[2]) / 255)).hue
    }

    @Test func aCoverOfOneColorHasThatColor() throws {
        let seeds = try #require(cover { _, _ in blue })
        #expect(abs(seeds.main.hue - hue(of: blue)) < 1)
        #expect(seeds.vivid == seeds.main)
        #expect(seeds.glow.allSatisfy { abs($0.hue - hue(of: blue)) < 1 })
    }

    @Test func theMainColorIsTheOneThereIsMostOf() throws {
        let seeds = try #require(cover { x, _ in x < 30 ? blue : red })
        #expect(abs(seeds.main.hue - hue(of: blue)) < 1)
    }

    @Test func theEdgesCountDouble() throws {
        // The middle has 1296 of 2304 pixels.
        let seeds = try #require(cover { x, y in (6..<42).contains(x) && (6..<42).contains(y) ? red : blue })
        #expect(abs(seeds.main.hue - hue(of: blue)) < 1)
    }

    @Test func theVividColorStandsOut() throws {
        let gray: [UInt8] = [200, 200, 200, 255]
        let seeds = try #require(cover { x, y in (10..<20).contains(x) && (10..<20).contains(y) ? red : gray })
        #expect(seeds.main.chroma < CoverSeeds.grayChroma)
        #expect(abs(try #require(seeds.vivid).hue - hue(of: red)) < 1)
    }

    @Test func aSpeckIsNoColorOfTheCover() throws {
        let seeds = try #require(cover { x, y in x < 5 && y < 5 ? red : [128, 128, 128, 255] })
        #expect(seeds.vivid == nil)
    }

    @Test(arguments: [0, 20, 128, 250, 255] as [UInt8])
    func aGrayCoverHasNoVividColor(gray: UInt8) throws {
        let seeds = try #require(cover { x, y in [gray, gray, gray, 255] })
        #expect(seeds.vivid == nil)
        #expect(seeds.main.chroma < 0.001)
    }

    @Test func whatIsTransparentDoesNotCount() throws {
        let seeds = try #require(cover { x, _ in x < 40 ? [0, 0, 0, 0] : red })
        #expect(abs(seeds.main.hue - hue(of: red)) < 1)
        #expect(seeds.glow.allSatisfy { abs($0.hue - hue(of: red)) < 1 })
        // Half transparent pixels come darker than their color is.
        let half = try #require(cover { _, _ in [110, 15, 20, 128] })
        #expect(abs(half.main.lightness - seeds.main.lightness) < 0.02)
    }

    @Test func thereMayBeNothingToSee() {
        #expect(cover { _, _ in [0, 0, 0, 0] } == nil)
        #expect(CoverSeeds(pixels: [], width: 48) == nil)
        #expect(CoverSeeds(pixels: [1, 2, 3, 255], width: 0) == nil)
        #expect(CoverSeeds(pixels: [1, 2, 3, 255], width: 2) == nil)
    }

    @Test func theGlowKeepsThePlaces() throws {
        let seeds = try #require(cover { x, y in y < 24 ? red : blue })
        #expect(seeds.glow.count == 16)
        #expect(seeds.glow.prefix(8).allSatisfy { abs($0.hue - hue(of: red)) < 1 })
        #expect(seeds.glow.suffix(8).allSatisfy { abs($0.hue - hue(of: blue)) < 1 })
    }

    @Test func theSameCoverHasTheSameColorsEachTime() throws {
        // Four colors with the same number of pixels, not in the order in which they would be found.
        let colors: [[UInt8]] = [red, blue, [30, 180, 60, 255], [230, 200, 20, 255]]
        let covers = (0..<20).map { _ in cover { x, y in colors[x / 24 + y / 24 * 2] } }
        #expect(Set(covers).count == 1)
    }
}
