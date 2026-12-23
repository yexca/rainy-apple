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

    @Test func aStarShowsEverywhereBeforeTheServerAnswers() async throws {
        try await stars.set(song, true) { isOn throws(APIError) in
            #expect(isOn)
            #expect(stars.isStarred(song))
        }
        #expect(stars.isStarred(song))
        #expect(stars.version == 1)
        #expect(!stars.isStarred(Album(id: "t1")))
    }

    @Test func aRefusedChangeIsUndone() async {
        await #expect(throws: APIError.invalidAnswer) {
            try await stars.set(starredSong, false) { _ throws(APIError) in throw .invalidAnswer }
        }
        #expect(stars.isStarred(starredSong))
        #expect(stars.version == 0)
    }

    @Test func theLastOfSeveralTapsStays() async throws {
        var sent: [Bool] = []
        try await stars.set(song, true) { isOn throws(APIError) in
            sent.append(isOn)
            // The listener taps again while the server has not answered.
            if isOn { try await stars.set(song, false) { _ throws(APIError) in Issue.record("Sent twice") } }
        }
        #expect(sent == [true, false])
        #expect(!stars.isStarred(song))
    }

    @Test func aNewerAnswerOfTheServerIsRight() async throws {
        let before = stars.now
        try await stars.set(song, true) { _ throws(APIError) in }
        stars.learn(from: [song], asked: before)
        #expect(stars.isStarred(song))
        stars.learn(from: Page(items: [song], total: 1), asked: stars.now)
        #expect(!stars.isStarred(song))
    }

    @Test func aListOfShowsTellsItsStars() async throws {
        let show = try #require(try JSONDecoder().decode(
            [ProgramShow].self, from: Data(#"[{"id": "a1", "starredAt": 1700000000000}]"#.utf8)
        ).first)
        try await stars.set(show.album, false) { _ throws(APIError) in }
        #expect(!stars.isStarred(show.album))
        stars.learn(from: [show], asked: stars.now)
        #expect(stars.isStarred(show.album))
    }

    @Test func songsInOtherAnswersTellTheirStars() async throws {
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
            try await stars.set(starredSong, false) { _ throws(APIError) in }
            #expect(!stars.isStarred(starredSong))
            stars.learn(from: answer, asked: stars.now)
            #expect(stars.isStarred(starredSong))
        }
    }
}
