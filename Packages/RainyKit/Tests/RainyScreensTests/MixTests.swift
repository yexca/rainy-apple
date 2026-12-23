import Foundation
import Testing
@testable import RainyModel
@testable import RainyScreens

struct MixPeriodTests {
    private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private static let berlin = TimeZone(identifier: "Europe/Berlin")!
    private static let honolulu = TimeZone(identifier: "Pacific/Honolulu")!

    @Test(arguments: [
        // A Sunday, a Monday, and the turn of a year.
        ("2026-10-04T14:59:59Z", tokyo, "2026-10-04", "2026-09-28", "2026-10-04T15:00:00Z"),
        ("2026-10-04T15:00:00Z", tokyo, "2026-10-05", "2026-10-05", "2026-10-05T15:00:00Z"),
        ("2026-10-04T15:00:00Z", honolulu, "2026-10-04", "2026-09-28", "2026-10-05T10:00:00Z"),
        ("2027-01-01T12:00:00Z", .gmt, "2027-01-01", "2026-12-28", "2027-01-02T00:00:00Z"),
        // This day has 25 hours, and this one 23.
        ("2026-10-24T22:00:00Z", berlin, "2026-10-25", "2026-10-19", "2026-10-25T23:00:00Z"),
        ("2026-03-28T23:00:00Z", berlin, "2026-03-29", "2026-03-23", "2026-03-29T22:00:00Z")
    ])
    func theDayAndTheWeekAreTheListeners(
        now: String, timeZone: TimeZone, day: String, week: String, end: String
    ) throws {
        let period = MixPeriod(at: try Date(now, strategy: .iso8601), in: timeZone)
        #expect(period.day == PartialDate(tag: day))
        #expect(period.week == PartialDate(tag: week))
        #expect(period.end == (try Date(end, strategy: .iso8601)))
    }
}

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
