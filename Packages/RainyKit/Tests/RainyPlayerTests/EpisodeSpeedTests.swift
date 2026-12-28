import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// How fast episodes play, and what depends on it.
@MainActor
struct EpisodeSpeedTests {
    /// An hour-long episode from its start, at one and a half times its speed.
    private func playing(
        _ entries: [QueueEntry]? = nil, _ change: (inout PlayerSettings) -> Void = { _ in }
    ) -> Player {
        let player = Player {
            $0.episodeSpeed = 1.5
            change(&$0)
        }
        player.send(.playList(entries ?? [QueueEntry(episode("e"))], startingAt: 0, shuffled: nil))
        player.send(.bookmark(.success(nil), of: "e"))
        player.signal(.playing(at: 0))
        return player
    }

    // MARK: What it is for

    @Test func onlyEpisodesPlayFaster() {
        let file = track("file", duration: 3600) { $0.program = true }
        let player = Player { $0.episodeSpeed = 1.5 }
        player.start(songs("a") + [song(inside: file), station()])
        player.send(.next)
        player.send(.next)
        #expect(player.effects.loads.map(\.rate) == [1, 1, 1])
        #expect(playing().effects.loads.map(\.rate) == [1.5])
    }

    @Test func theSongAfterAnEpisodePlaysAsItIs() {
        let player = playing([QueueEntry(episode("e")), QueueEntry(track("a"))]) { $0.preloadsNext = true }
        player.send(.seek(to: 3500))
        player.signal(.playing(at: 3500))
        #expect(player.wait(60).preloads.map(\.rate) == [1])
        player.wait(100 / 1.5 - 60)
        player.signal(.ended(at: 3600))
        player.signal(.playing(at: 0))
        player.wait(10)
        #expect(player.current == "a")
        #expect(player.position == 10)
    }

    // MARK: The clock

    @Test func thePositionMovesWithTheSpeed() {
        let player = playing()
        player.wait(100)
        #expect(player.position == 150)
        player.send(.pause)
        player.wait(100)
        #expect(player.position == 150)
        #expect(player.state.heard == 150)
    }

    @Test func anotherSpeedCountsFromWhereTheEpisodeIs() throws {
        let player = playing()
        player.wait(100)
        let ticket = try #require(player.ticket)
        let effects = player.change { $0.episodeSpeed = 2 }
        #expect(effects.contains(.setRate(2, for: ticket)))
        #expect(effects.loads == [])
        #expect(player.position == 150)
        player.wait(10)
        #expect(player.position == 170)
        #expect(abs(player.state.heard - 170) < 0.001)
        #expect(player.phase == .playing)
    }

    @Test func aPausedEpisodeGoesOnAtItsNewSpeed() throws {
        let player = playing()
        player.send(.pause)
        let ticket = try #require(player.ticket)
        #expect(player.change { $0.episodeSpeed = 0.75 }.contains(.setRate(0.75, for: ticket)))
        #expect(player.phase == .paused)
        player.send(.play)
        player.signal(.playing(at: 0))
        player.wait(100)
        #expect(player.position == 75)
    }

    @Test func musicHearsNothingOfIt() {
        let player = Player()
        player.start(songs("a"))
        #expect(player.change { $0.episodeSpeed = 2 } == [])
        player.wait(10)
        #expect(player.position == 10)
    }

    // MARK: What has its time

    @Test func whatFollowsIsPreloadedTwentySecondsBefore() {
        let player = playing([QueueEntry(episode("e")), QueueEntry(track("a"))]) { $0.preloadsNext = true }
        player.send(.seek(to: 3300))
        player.signal(.playing(at: 3300))
        // 300 seconds of the episode are left, which take 200.
        #expect(player.wait(179.9).preloads == [])
        #expect(player.wait(0.2).preloads.map(\.source) == [.original("a")])
    }

    @Test func theSleepTimerFadesOutInTimeForTheEnd() {
        let player = playing()
        player.send(.setSleep(.endOfEntry))
        player.send(.seek(to: 3300))
        player.signal(.playing(at: 3300))
        let fade = StopTimer.fade
        #expect(player.wait(200 - fade - 0.1).volumes.isEmpty)
        #expect(player.wait(0.2).volumes.last?.0 == 0)
    }

    @Test func aPlayCountsForTheHeardPartOfTheEpisode() {
        let player = playing([QueueEntry(episode("e", duration: 300))])
        // Half of it, at one and a half times its speed.
        #expect(player.wait(99.9).plays == [])
        #expect(player.wait(0.2).plays == ["e"])
    }

    @Test func theLockScreenIsToldTheSpeedAndNothingInBetween() {
        let player = playing()
        #expect(player.effects.shown.last??.rate == 1.5)
        #expect(player.wait(600).shown.isEmpty)
        #expect(player.change { $0.episodeSpeed = 1 }.shown.last??.rate == 1)
        #expect(player.wait(600).shown.isEmpty)
    }

    // MARK: Skipping

    @Test func skippingMovesFromWhereTheEpisodeIs() {
        let player = playing()
        player.wait(100)
        #expect(player.send(.skip(by: 30)).contains(.seek(to: 180)))
        // Before the first jump has arrived.
        #expect(player.send(.skip(by: 30)).contains(.seek(to: 210)))
        #expect(player.send(.remote(.skip(by: -15))).contains(.seek(to: 195)))
        #expect(player.position == 195)
    }

    @Test func skippingStaysInTheEpisode() {
        let player = playing()
        player.wait(4)
        player.send(.skip(by: -15))
        #expect(player.position == 0)
        player.send(.seek(to: 3590))
        player.send(.skip(by: 30))
        #expect(player.position == 3599)
        #expect(player.current == "e")
    }

    @Test func nothingIsSkippedBeforeItIsKnownWhereAnEpisodeGoesOn() {
        let player = Player()
        #expect(!player.state.canSkip)
        player.send(.playList([QueueEntry(episode("e"))], startingAt: 0, shuffled: nil))
        #expect(!player.state.canSkip)
        #expect(player.send(.skip(by: 30)) == [])
        #expect(player.send(.bookmark(.success(1800), of: "e")).loads.first?.start == 1800)
        #expect(player.state.canSkip)
        player.send(.skip(by: 30))
        #expect(player.position == 1830)
    }

    @Test func aStationHasNothingToSkip() {
        let player = Player()
        player.start([station()])
        #expect(!player.state.canSkip)
        #expect(player.send(.skip(by: 30)) == [])
    }
}
