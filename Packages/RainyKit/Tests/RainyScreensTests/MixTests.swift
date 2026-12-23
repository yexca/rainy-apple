import Foundation
import Testing
@testable import RainyModel
@testable import RainyScreens

struct MixTests {
    private func track(_ album: String, cover: String? = nil, artists: String...) -> Track {
        var track = Track(id: Track.ID(UUID().uuidString))
        track.albumId = Album.ID(album)
        track.coverArt = cover ?? "cover-\(album)"
        track.artist = artists.joined(separator: " & ")
        if artists.count > 1 { track.artists = artists.map { ArtistRef(id: Artist.ID($0), name: $0) } }
        return track
    }

    @Test func aWeekEndsOnItsSunday() {
        let weekly = Mix(WeeklyMix(week: "2026-12-28"))
        #expect(weekly.start == PartialDate(year: 2026, month: 12, day: 28))
        #expect(weekly.end == PartialDate(year: 2027, month: 1, day: 3))
        let daily = Mix(DailyMix(date: "2026-12-28"))
        #expect(daily.end == daily.start)
        #expect(Mix(DailyMix(date: "soon")).start == nil)
    }

    @Test func fourAlbumsMakeAPicture() {
        let four = [track("a"), track("a"), track("b", cover: ""), track("b"), track("c"), track("d"), track("e")]
        #expect(Mix(DailyMix(tracks: four)).covers == ["cover-a", "cover-b", "cover-c", "cover-d"])
        #expect(Mix(DailyMix(tracks: Array(four.prefix(5)))).covers == ["cover-a"])
        #expect(Mix(DailyMix()).covers.isEmpty)
    }

    @Test func everyArtistIsNamedOnce() {
        let tracks = [
            track("a", artists: "Rain", "Fog"), track("b", artists: "Rain"), track("c", artists: ""),
            track("d", artists: "Mist"), track("e", artists: "Hail")
        ]
        #expect(Mix(DailyMix(tracks: tracks)).artists == ["Rain", "Fog", "Mist", "Hail"])
    }
}

struct PickReasonTests {
    @Test(arguments: [
        ("newArtist", "", PickReason.newArtist), ("rareArtist", "", .rareArtist),
        ("newGenre", "Jazz", .newGenre("Jazz")), ("rareGenre", "Jazz", .rareGenre("Jazz")),
        // A genre without a name says nothing, and a later server may have other reasons.
        ("newGenre", "", nil), ("fullMoon", "Jazz", nil)
    ])
    func onlyKnownReasonsAreTold(kind: String, name: String, reason: PickReason?) {
        #expect(PickReason(SongPicks.Reason(kind: .init(rawValue: kind), name: name)) == reason)
    }
}
