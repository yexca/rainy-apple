import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// ReplayGain, the slider, and the stop timers that fade it out.
@MainActor
struct VolumeTests {
    private static func gains(_ effects: some Sequence<PlayerEffect>) -> [Float] {
        effects.compactMap { if case .setGain(let gain, _, _) = $0 { gain } else { nil } }
    }

    private static func measured(_ effects: some Sequence<PlayerEffect>) -> [Track.ID] {
        effects.compactMap { if case .measureLoudness(let track) = $0 { track } else { nil } }
    }

    // MARK: ReplayGain

    @Test func aTaggedTrackLoadsWithItsGain() {
        let player = Player { $0.replayGain = .track }
        player.start([QueueEntry(track("a") { $0.rgTrackGain = -20 })] + songs("b"))
        #expect(player.effects.loads.first?.gain == 0.1)
        #expect(Self.measured(player.effects) == ["b"])
    }

    @Test func measuredLoudnessMovesTheGainOfWhatPlaysAndOfWhatIsPreloaded() throws {
        let player = Player {
            $0.replayGain = .track
            $0.preloadsNext = true
        }
        player.start(songs("a", "b"))
        #expect(player.effects.loads.first?.gain == 1)
        #expect(Self.measured(player.effects) == ["a"])
        let first = player.send(.loudness(.success(Loudness(gain: -20, peak: 1)), of: "a"))
        #expect(first.contains(.setGain(0.1, for: try #require(player.ticket), over: 0.4)))
        #expect(Self.measured(first) == ["b"])

        let preload = try #require(player.wait(165).preloads.first)
        #expect(preload.gain == 1)
        let second = player.send(.loudness(.success(Loudness(gain: -40, peak: 1)), of: "b"))
        #expect(second.contains(.setGain(0.01, for: preload.ticket, over: 0.4)))
        player.wait(15)
        player.signal(.ended(at: 180))
        #expect(Self.gains(player.signal(.playing(at: 0))) == [])
    }

    @Test func changingTheModeChangesTheGainAtOnce() {
        let player = Player()
        player.start([QueueEntry(track("a") {
            $0.rgTrackGain = -20
            $0.rgAlbumGain = -40
        })])
        #expect(player.effects.loads.first?.gain == 1)
        for (mode, gain) in [(ReplayGainMode.track, 0.1), (.album, 0.01), (.off, 1)] as [(ReplayGainMode, Float)] {
            var settings = player.state.settings
            settings.replayGain = mode
            #expect(Self.gains(player.send(.change(settings))) == [gain])
        }
    }

    @Test func aBusyServerIsAskedAgainWhilePlaying() {
        let player = Player { $0.replayGain = .track }
        player.start(songs("a"))
        player.send(.loudness(.failure(.busy(retryAfter: 7)), of: "a"))
        #expect(Self.measured(player.wait(6.9)) == [])
        #expect(Self.measured(player.wait(0.2)) == ["a"])
        player.send(.loudness(.failure(.busy(retryAfter: 7)), of: "a"))
        player.send(.pause)
        #expect(Self.measured(player.wait(60)) == [])
        #expect(Self.measured(player.send(.play)) == ["a"])
    }

    // MARK: The slider

    @Test func theSliderIsSquaredAndMutingKeepsIt() {
        let player = Player()
        player.start(songs("a"))
        #expect(player.effects.volumes.map(\.0) == [1])
        func change(_ change: (inout PlayerSettings) -> Void) -> [Float] {
            var settings = player.state.settings
            change(&settings)
            return player.send(.change(settings)).volumes.map(\.0)
        }
        #expect(change { $0.volume = 0.5 } == [0.25])
        #expect(change { $0.isMuted = true } == [0])
        #expect(change { $0.volume = 0.1 } == [])
        #expect(change { $0.isMuted = false } == [0.01])
    }

    // MARK: Stop timers

    @Test func aSleepTimerFadesOutAndStops() throws {
        let player = Player()
        player.start([QueueEntry(track("a", duration: 600))])
        player.send(.sleep(minutes: 1))
        #expect(player.wait(49.9).volumes.isEmpty)
        let fade = player.wait(0.2).volumes
        #expect(fade.map(\.0) == [1, 0])
        #expect(abs((fade.last?.1 ?? 0) - 10) < 0.01)
        let stop = player.wait(10)
        #expect(player.phase == .paused)
        #expect(player.position == 60)
        #expect(player.state.notices.stop == .sleep)
        #expect(player.state.stopTimer.sleep == nil)
        // The volume is back for the next time, but not before the sound is gone.
        let pause = try #require(stop.firstIndex(of: .pause))
        #expect(stop.firstIndex(of: .setVolume(1, over: 0)) ?? 0 > pause)
        player.send(.play)
        #expect(player.state.notices.stop == nil)
    }

    @Test func movingTheTimerDuringTheFadeBringsTheVolumeBack() {
        let player = Player()
        player.start([QueueEntry(track("a", duration: 600))])
        player.send(.sleep(minutes: 1))
        player.wait(55)
        #expect(player.send(.extendSleep(minutes: 5)).contains(.setVolume(1, over: 0.4)))
        #expect(player.wait(200).volumes.isEmpty)
        player.wait(96)
        #expect(player.send(.setSleep(nil)).contains(.setVolume(1, over: 0.4)))
        player.wait(100)
        #expect(player.phase == .playing)
    }

    @Test func theVolumeCanChangeDuringTheFade() {
        let player = Player()
        player.start([QueueEntry(track("a", duration: 600))])
        player.send(.sleep(minutes: 1))
        player.wait(55)
        var settings = player.state.settings
        settings.volume = 0.5
        let volumes = player.send(.change(settings)).volumes
        #expect(volumes.map(\.0) == [0.125, 0])
        #expect(volumes.last?.1 == 5)
    }

    @Test func theEndOfTheEntryStopsPlaybackAtTheNextOne() {
        let player = Player { $0.preloadsNext = true }
        player.start(songs("a", "b"))
        player.send(.setSleep(.endOfEntry))
        let effects = player.wait(180)
        #expect(effects.preloads == [])
        #expect(effects.volumes.map(\.0) == [1, 0])
        #expect(player.signal(.ended(at: 180)).loads == [])
        #expect(player.current == "b")
        #expect(player.position == 0)
        #expect(player.phase == .paused)
        #expect(player.state.notices.stop == .sleep)
        #expect(player.state.stopTimer.sleep == nil)
        #expect(player.send(.play).loads.map(\.source) == [.original("b")])
    }

    @Test func theEndOfTheLastEntryDoesNotWaitForMoreSongs() {
        let player = Player { $0.isInfinite = true }
        player.start(songs("a"))
        player.send(.setSleep(.endOfEntry))
        player.wait(180)
        player.signal(.ended(at: 180))
        #expect(!player.state.awaitsSongs)
        #expect(player.state.notices.stop == .sleep)
    }

    @Test func aSeekMovesTheFadeAtTheEndOfTheEntry() {
        let player = Player()
        player.start(songs("a"))
        player.send(.setSleep(.endOfEntry))
        #expect(player.wait(175).volumes.map(\.0) == [1, 0])
        #expect(player.send(.seek(to: 20)).contains(.setVolume(1, over: 0.4)))
        #expect(player.signal(.playing(at: 20)).volumes.isEmpty)
        #expect(player.wait(149).volumes.isEmpty)
        #expect(player.wait(2).volumes.map(\.0) == [1, 0])
    }

    @Test func aStationTurnsOffTheEndOfTheEntry() {
        let player = Player()
        player.start(songs("a") + [station()])
        player.send(.setSleep(.endOfEntry))
        player.send(.next)
        #expect(player.state.stopTimer.sleep == nil)
        player.send(.setSleep(.endOfEntry))
        #expect(player.state.stopTimer.sleep == nil)
    }

    @Test func playbackStopsWhenTheListenerIsAwayAndTheTimerStaysOn() {
        let player = Player {
            $0.stopsWhenAway = true
            $0.awayMinutes = 5
        }
        player.start([QueueEntry(track("a", duration: 3600))])
        player.wait(200)
        player.send(.activity)
        player.wait(299)
        #expect(player.phase == .playing)
        player.wait(2)
        #expect(player.phase == .paused)
        #expect(player.state.notices.stop == .away)
        #expect(player.state.stopTimer.awayAt == nil)
        player.wait(3600)
        // The next activity starts it again.
        player.send(.play)
        player.signal(.playing(at: 499))
        player.wait(301)
        #expect(player.state.notices.stop == .away)
        #expect(player.phase == .paused)
    }

    @Test func aCommandFromTheLockScreenIsActivityAndPlaybackIsNot() {
        let player = Player { $0.stopsWhenAway = true }
        player.start(songs("a", "b"))
        let first = player.state.stopTimer.awayAt
        player.wait(60)
        #expect(player.state.stopTimer.awayAt == first)
        player.send(.remote(.next))
        #expect(player.state.stopTimer.awayAt == player.now.date + 30 * 60)
    }

    @Test func turningOffTheTimerForBeingAwayRemovesItsDeadline() {
        let player = Player { $0.stopsWhenAway = true }
        player.start(songs("a"))
        #expect(player.state.stopTimer.awayAt != nil)
        player.change { $0.stopsWhenAway = false }
        #expect(player.state.stopTimer.awayAt == nil)
        player.send(.activity)
        #expect(player.state.stopTimer.awayAt == nil)
    }

    @Test func aTimerThatRanOutWhileTheAppSleptDoesNotStopWhatStartsNow() {
        let player = Player { $0.stopsWhenAway = true }
        player.start(songs("a"))
        player.send(.sleep(minutes: 1))
        player.send(.pause)
        player.sleep(7200)
        player.send(.play)
        #expect(player.phase == .loading)
        #expect(player.state.notices.stop == nil)
        #expect(player.state.stopTimer == StopTimer(awayAt: player.now.date + 30 * 60))
    }

    @Test func aTimerThatEndsWhilePausedSaysNothing() {
        let player = Player()
        player.start(songs("a"))
        player.send(.sleep(minutes: 1))
        player.send(.pause)
        player.wait(120)
        #expect(player.state.stopTimer.sleep == nil)
        #expect(player.state.notices.stop == nil)
    }
}
