import RainyModel
import Testing
@testable import RainyScreens

@MainActor
struct WindowColorsTests {
    private let colors = WindowColors()
    private let album = Destination.album(Album.ID("a"))
    private let artist = Destination.artist(Artist.ID("b"))

    private static func seeds(_ hue: Double) -> CoverSeeds {
        CoverSeeds(main: Oklch(lightness: 0.5, chroma: 0.1, hue: hue), vivid: nil)
    }

    // MARK: Whose cover

    @Test func aPageWithACoverComesBeforeTheSong() {
        colors.note("page", of: album)
        #expect(colors.choice(on: album, playing: "song") == .cover("page"))
        #expect(colors.choice(on: album, playing: nil) == .cover("page"))
    }

    @Test(arguments: [nil, .section(.albums), .mix(.daily)] as [Destination?])
    func otherPagesFollowTheSong(page: Destination?) {
        #expect(colors.choice(on: page, playing: "song") == .cover("song"))
        #expect(colors.choice(on: page, playing: "") == .plain)
        #expect(colors.choice(on: page, playing: nil) == .plain)
    }

    @Test func aPageOnItsWayKeepsTheColors() {
        #expect(colors.choice(on: album, playing: "song") == .undecided)
    }

    @Test func aPageWithoutACoverFollowsTheSong() {
        colors.note("", of: album)
        #expect(colors.choice(on: album, playing: "song") == .cover("song"))
        #expect(colors.choice(on: album, playing: nil) == .plain)
    }

    @Test func aPageThatCannotBeLoadedFollowsTheSong() {
        colors.note(nil, of: album)
        #expect(colors.choice(on: album, playing: "song") == .cover("song"))
        colors.note("page", of: album)
        #expect(colors.choice(on: album, playing: "song") == .cover("page"))
    }

    @Test func thePageBeforeHasItsColorsAtOnce() {
        colors.note("page", of: album)
        colors.note("other", of: artist)
        #expect(colors.choice(on: artist, playing: nil) == .cover("other"))
        #expect(colors.choice(on: album, playing: nil) == .cover("page"))
    }

    // MARK: The colors on the screen

    @Test func theColorsStayUntilTheNextOnesAreThere() async {
        await colors.follow(.cover("a")) { _ in Self.seeds(1) }
        #expect(colors.seeds == Self.seeds(1))
        await colors.follow(.undecided) { _ in Self.seeds(2) }
        #expect(colors.seeds == Self.seeds(1))
        await colors.follow(.cover("b")) { _ in
            #expect(colors.seeds == Self.seeds(1))
            return Self.seeds(2)
        }
        #expect(colors.seeds == Self.seeds(2))
        await colors.follow(.plain) { _ in nil }
        #expect(colors.seeds == nil)
    }

    @Test func aPictureThatIsNotThereLooksAsUsual() async {
        await colors.follow(.cover("a")) { _ in Self.seeds(1) }
        await colors.follow(.cover("b")) { _ in nil }
        #expect(colors.seeds == nil)
    }

    @Test func whatIsOldChangesNothingWhenItArrives() async {
        await colors.follow(.cover("a")) { _ in
            // The next song came while this cover was on its way.
            await colors.follow(.cover("b")) { _ in Self.seeds(2) }
            return Self.seeds(1)
        }
        #expect(colors.seeds == Self.seeds(2))
    }

    // MARK: Each cover once

    @Test func aCoverIsLookedAtOnce() async {
        let cache = CoverSeedsCache()
        var looks = 0
        let look = { @MainActor @Sendable () async -> CoverSeeds? in
            looks += 1
            await Task.yield()
            return Self.seeds(1)
        }
        let asked = (0..<2).map { _ in Task { await cache.seeds(of: "a", look) } }
        for task in asked { #expect(await task.value == Self.seeds(1)) }
        #expect(await cache.seeds(of: "a", look) == Self.seeds(1))
        #expect(looks == 1)
    }

    @Test func aCoverThatWasNotThereIsAskedForAgain() async {
        let cache = CoverSeedsCache()
        #expect(await cache.seeds(of: "a") { nil } == nil)
        #expect(await cache.seeds(of: "a") { Self.seeds(1) } == Self.seeds(1))
    }
}
