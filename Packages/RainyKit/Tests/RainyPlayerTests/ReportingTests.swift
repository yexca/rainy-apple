import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// Now playing, plays and bookmarks.
@MainActor
struct ReportingTests {
    // MARK: Plays

    @Test(arguments: [(100.0, 50.0), (3000, 240), (0, 240)])
    func aPlayCountsAfterHalfOfTheTrackOrFourMinutes(duration: TimeInterval, threshold: TimeInterval) {
        let player = Player()
        player.send(.playList([QueueEntry(track("a", duration: duration))], startingAt: 0, shuffled: nil))
        player.wait(3)
        let start = player.now.date
        #expect(player.signal(.playing(at: 0)).contains(.reportNowPlaying("a")))
        #expect(player.wait(threshold - 0.1).plays == [])
        #expect(player.wait(0.2).contains(.submitPlay("a", startedAt: start)))
        #expect(player.wait(10).plays == [])
    }

    @Test func onlyTimeWithSoundCounts() {
        let player = Player()
        player.start([QueueEntry(track("a", duration: 100))])
        player.wait(20)
        player.send(.pause)
        player.wait(500)
        player.send(.play)
        player.wait(5)
        player.signal(.playing(at: 20))
        player.send(.seek(to: 95))
        player.wait(5)
        player.send(.seek(to: 40))
        player.signal(.playing(at: 40))
        player.wait(10)
        player.signal(.stalled(at: 50))
        player.wait(2)
        player.signal(.playing(at: 50))
        #expect(player.wait(19.9).plays == [])
        #expect(player.wait(0.2).plays == ["a"])
        #expect(player.effects.filter { $0 == .reportNowPlaying("a") }.count == 1)
    }

    @Test func eachRepetitionIsANewPlay() {
        let player = Player {
            $0.repeatMode = .one
            $0.preloadsNext = true
        }
        player.start(songs("a"))
        for _ in 1...3 {
            #expect(player.wait(180).plays == ["a"])
            player.signal(.ended(at: 180))
            #expect(player.signal(.playing(at: 0)).contains(.reportNowPlaying("a")))
        }
    }

    @Test func aReloadContinuesThePlay() {
        let player = Player()
        player.start([QueueEntry(track("a", duration: 100))])
        player.wait(30)
        player.signal(.failed(.unreachable, at: 30))
        player.answer(.reachable)
        player.signal(.playing(at: 30))
        #expect(player.wait(20.1).plays == ["a"])
        #expect(player.effects.filter { $0 == .reportNowPlaying("a") }.count == 1)
    }

    @Test func aRestartWithinTheSongIsTheSamePlay() {
        let player = Player()
        player.start([QueueEntry(track("a", duration: 100))])
        #expect(player.wait(60).plays == ["a"])
        player.send(.previous)
        player.signal(.playing(at: 0))
        #expect(player.wait(60).plays == [])
    }

    @Test func stationsAndSongsInsideAFileReportNothing() {
        for entry in [station(), song()] {
            let player = Player()
            player.start([entry])
            let effects = player.wait(1000)
            #expect(effects.plays == [])
            #expect(!player.effects.contains { if case .reportNowPlaying = $0 { true } else { false } })
        }
    }

    // MARK: Bookmarks

    private let show = QueueEntry(episode("e"))

    /// An episode whose bookmark was read.
    private func listening(bookmark: TimeInterval? = nil) -> Player {
        let player = Player()
        player.send(.playList([show] + songs("b"), startingAt: 0, shuffled: nil))
        player.send(.bookmark(.success(bookmark), of: "e"))
        player.signal(.playing(at: bookmark ?? 0))
        return player
    }

    @Test func anEpisodeLoadsAtItsBookmark() {
        let player = Player()
        let first = player.send(.playList([show], startingAt: 0, shuffled: nil))
        #expect(first.contains(.readBookmark("e")))
        #expect(first.loads == [])
        #expect(player.phase == .loading)
        #expect(player.send(.bookmark(.success(1200), of: "e")).loads.first?.start == 1200)
        #expect(player.position == 1200)
    }

    @Test func aPausedEpisodeGoesOnWithoutAnotherLoad() {
        let player = listening(bookmark: 1200)
        player.send(.pause)
        let effects = player.send(.play)
        #expect(effects.contains(.play))
        #expect(effects.loads == [])
    }

    @Test func anEpisodeWithoutAUsefulBookmarkStartsOver() {
        for bookmark in [nil, 4, 3580] as [TimeInterval?] {
            #expect(listening(bookmark: bookmark).effects.loads.first?.start == 0)
        }
    }

    @Test func theBookmarkIsWaitedForUpToFourSeconds() {
        let player = Player()
        player.send(.playList([show], startingAt: 0, shuffled: nil))
        #expect(player.wait(3.9).loads == [])
        let effects = player.wait(0.2)
        #expect(effects.contains(.cancel(.bookmark)))
        #expect(effects.loads.first?.start == 0)
        #expect(player.send(.bookmark(.success(1200), of: "e")) == [], "Too late")
    }

    @Test func aBookmarkNobodyCouldReadIsReadAgainAndNotSavedOver() {
        let player = Player()
        player.send(.playList(songs("a") + [show], startingAt: 0, shuffled: nil))
        player.signal(.playing(at: 0))
        player.send(.next)
        #expect(player.send(.bookmark(.failure(.failed), of: "e")).loads.first?.start == 0)
        player.signal(.failed(.unreachable, at: 0))
        player.answer(.unreachable)
        player.wait(10)

        // Paused, and played again once the server is back.
        player.send(.pause)
        player.send(.play)
        #expect(player.answer(.reachable).contains(.readBookmark("e")))
        #expect(player.send(.bookmark(.success(1200), of: "e")).loads.first?.start == 1200)
        #expect(player.effects.savedBookmarks == [])
    }

    @Test func anotherSongWhileTheBookmarkIsReadWins() {
        let player = Player()
        player.send(.playList([show] + songs("b"), startingAt: 0, shuffled: nil))
        let effects = player.send(.next)
        #expect(effects.contains(.cancel(.bookmark)))
        #expect(effects.loads.map(\.source) == [.original("b")])
        #expect(player.send(.bookmark(.success(1200), of: "e")) == [])
        #expect(player.position == 0)
    }

    @Test(arguments: [true, false])
    func aPauseOrASeekWhileTheBookmarkIsReadWins(pauses: Bool) {
        let player = Player()
        player.send(.playList([show], startingAt: 0, shuffled: nil))
        if pauses {
            player.send(.pause)
            #expect(player.send(.bookmark(.success(1200), of: "e")) == [])
            #expect(player.send(.play).contains(.readBookmark("e")))
        } else {
            #expect(player.send(.seek(to: 700)).loads.first?.start == 700)
            #expect(player.send(.bookmark(.success(1200), of: "e")) == [])
            #expect(player.position == 700)
        }
    }

    @Test func thePositionIsSavedEveryFifteenSecondsOfPlayback() {
        let player = listening(bookmark: 100)
        #expect(player.wait(14.9).savedBookmarks == [])
        #expect(player.wait(30.2).savedBookmarks == [115, 130, 145])
        player.signal(.stalled(at: 145))
        player.signal(.received)
        #expect(player.wait(2).savedBookmarks == [])
    }

    @Test func thePositionIsSavedOnEveryChange() {
        let player = listening(bookmark: 100)
        player.wait(3)
        #expect(player.send(.pause).savedBookmarks == [103])
        #expect(player.send(.seek(to: 500)).savedBookmarks == [500])
        player.send(.play)
        player.signal(.playing(at: 500))
        player.wait(3)
        #expect(player.send(.enteredBackground).savedBookmarks == [503])
        player.wait(3)
        #expect(player.send(.next).savedBookmarks == [506])
        #expect(player.send(.previous).savedBookmarks == [])
    }

    @Test func anEpisodeThatPlayedToItsEndHasNoBookmark() {
        let player = listening(bookmark: 3500)
        #expect(player.wait(75).savedBookmarks == [3515, 3530, 3545, 3560, nil])
        player.wait(25)
        #expect(player.signal(.ended(at: 3600)).savedBookmarks == [], "It is removed already")

        let short = listening(bookmark: 3569)
        #expect(short.signal(.ended(at: 3600)).savedBookmarks == [nil])
    }

    @Test func anEpisodeThatRepeatsStartsOver() {
        let player = listening(bookmark: 3000)
        player.change { $0.repeatMode = .one }
        player.wait(600)
        let effects = player.signal(.ended(at: 3600))
        #expect(effects.loads.first?.start == 0)
        #expect(!effects.contains(.readBookmark("e")))
    }

    @Test func aBookmarkThatDidNotArriveIsSentAgain() {
        let player = listening(bookmark: 100)
        player.wait(3)
        #expect(player.send(.pause).savedBookmarks == [103])
        #expect(player.send(.enteredBackground).savedBookmarks == [])
        player.send(.bookmarkNotSaved("e"))
        #expect(player.send(.enteredBackground).savedBookmarks == [103])
    }
}
