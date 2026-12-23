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
}
