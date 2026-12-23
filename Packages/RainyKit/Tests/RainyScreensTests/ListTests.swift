import Foundation
import RainyModel
import Testing
@testable import KitSupport
@testable import RainyScreens

struct ListTests {
    @Test func artistsByLetter() {
        let artists = [("1", "#"), ("Anna", "A"), ("Ángel", "A"), ("Ben", "B"), ("?", "")].map { name, key in
            var artist = Artist(id: EntityID(name))
            artist.indexKey = key
            return artist
        }
        let sections = ArtistSection.sections(of: artists)
        #expect(sections.map(\.letter) == ["#", "A", "B"])
        #expect(sections.map { $0.artists.map(\.id.rawValue) } == [["1", "?"], ["Anna", "Ángel"], ["Ben"]])
    }

    @Test func tracksByDisc() {
        let tracks = [(0, ""), (1, ""), (2, "Live"), (2, "Live")].enumerated().map { index, disc in
            var track = Track(id: EntityID("t\(index)"))
            (track.discNumber, track.discSubtitle) = disc
            return track
        }
        let discs = Disc.discs(of: tracks)
        #expect(discs.map(\.number) == [1, 2])
        #expect(discs.map(\.tracks.count) == [2, 2])
        #expect(discs[1].subtitle == "Live")
    }

    /// Somebody who only presents programs has nothing to play or to add.
    @Test func anArtistWithoutSongsHasNoCollection() {
        var artist = Artist(id: "r1")
        #expect(artist.songs == nil)
        artist.songCount = 1
        #expect(artist.songs == .artist("r1"))
    }
}

@Suite(.ownDirectory)
@MainActor
struct RecentSearchesTests {
    @Test func theLatestIsFirstAndTheyStay() {
        let directory = TestDirectory.url
        let searches = RecentSearches(in: directory)
        for text in ["blue", "  ", " rain ", "Blue"] { searches.add(text) }
        #expect(searches.texts == ["Blue", "rain"])
        #expect(RecentSearches(in: directory).texts == ["Blue", "rain"])
        searches.remove("rain")
        for number in 0..<20 { searches.add("search \(number)") }
        #expect(searches.texts.count == RecentSearches.limit)
        #expect(searches.texts.first == "search 19")
        searches.clear()
        #expect(RecentSearches(in: directory).texts.isEmpty)
    }
}
