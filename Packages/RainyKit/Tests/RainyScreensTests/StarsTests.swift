import Foundation
import RainyAPI
import RainyModel
import Testing
@testable import RainyModel
@testable import RainyScreens

@MainActor
struct StarsTests {
    private let stars = Stars()
    private let song = Track(id: "t1")
    private var starredSong: Track {
        var song = song
        song.starredAt = .now
        return song
    }

    /// The server took a change.
    private func note(_ isStarred: Bool, for item: some Starrable) { stars.note(isStarred, for: Stars.Key(item)) }

    @Test func whatTheServerTookShowsEverywhere() {
        note(true, for: song)
        #expect(stars.isStarred(song))
        #expect(stars.version == 1)
        #expect(!stars.isStarred(Album(id: "t1")))
    }

    @Test func whatTheServerDoesNotKnowYetGoesFirst() {
        var unsent: [Stars.Key: Bool] = [Stars.Key(song): true]
        stars.unsent = { unsent[$0] }
        #expect(stars.isStarred(song))
        #expect(stars.version == 0, "The server's lists are as they were")
        note(false, for: song)
        stars.learn(from: [song], asked: stars.now)
        #expect(stars.isStarred(song))
        unsent = [:]
        #expect(!stars.isStarred(song))
    }

    @Test func aNewerAnswerOfTheServerIsRight() {
        let before = stars.now
        note(true, for: song)
        stars.learn(from: [song], asked: before)
        #expect(stars.isStarred(song))
        stars.learn(from: Page(items: [song], total: 1), asked: stars.now)
        #expect(!stars.isStarred(song))
    }

    @Test func aListOfShowsTellsItsStars() throws {
        let show = try #require(try JSONDecoder().decode(
            [ProgramShow].self, from: Data(#"[{"id": "a1", "starredAt": 1700000000000}]"#.utf8)
        ).first)
        note(false, for: show.album)
        #expect(!stars.isStarred(show.album))
        stars.learn(from: [show], asked: stars.now)
        #expect(stars.isStarred(show.album))
    }

    @Test func songsInOtherAnswersTellTheirStars() throws {
        var play = Play(id: 1)
        play.track = starredSong
        var report = try JSONDecoder().decode(ListeningReport.self, from: Data("{}".utf8))
        report.topTracks = [ListeningReport.TopEntry(id: "t1"), ListeningReport.TopEntry(id: "t1")]
        report.topTracks[1].track = starredSong
        let answers: [any CarriesStars] = [
            DailyMix(tracks: [starredSong]), WeeklyMix(tracks: [starredSong]), SongPicks(rediscover: [starredSong]),
            Page(items: [play], total: 1), report
        ]
        for answer in answers {
            note(false, for: starredSong)
            #expect(!stars.isStarred(starredSong))
            stars.learn(from: answer, asked: stars.now)
            #expect(stars.isStarred(starredSong))
        }
    }
}
