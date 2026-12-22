import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

@MainActor
struct InfiniteModeTests {
    private func infinite(_ entries: [QueueEntry], at index: Int = 0) -> Player {
        let player = Player { $0.isInfinite = true }
        player.start(entries, at: index)
        return player
    }

    private func answer(_ player: Player, _ ids: String...) -> [PlayerEffect] {
        let request = player.effects.searches.last?.number ?? 0
        return player.send(.songs(ids.map { track($0) }, request: request))
    }

    @Test func songsAreAskedForWhenTheQueueRunsLowAndAddedAsSuggestions() {
        let player = infinite(songs("a", "b", "c", "d"))
        #expect(player.effects.searches == [])
        let request = player.send(.next).searches.first
        #expect(request?.seeds == ["a", "b", "c", "d"])
        #expect(Set(request?.excluding ?? []) == ["a", "b", "c", "d"])
        #expect(answer(player, "x", "a", "y").searches.isEmpty)
        #expect(player.queue == ["a", "b", "c", "d", "x", "y"])
        #expect(player.state.queue.entries.map(\.isSuggestion) == [false, false, false, false, true, true])
        // What the listener adds plays before them.
        player.send(.addToQueue(songs("e")))
        #expect(player.queue == ["a", "b", "c", "d", "e", "x", "y"])
    }

    @Test func theSkipSettingsApplyToSuggestions() {
        let player = infinite(songs("a"))
        player.change { $0.skipsInstrumentals = true }
        _ = answer(player, "x (Instrumental)", "y")
        #expect(player.queue == ["a", "y"])
        #expect(player.state.notices.leftOut == nil)
    }

    @Test func nothingIsAskedForWhileRepeating() {
        let player = Player {
            $0.isInfinite = true
            $0.repeatMode = .all
        }
        player.start(songs("a"))
        #expect(player.effects.searches == [])
        var settings = player.state.settings
        settings.repeatMode = .off
        #expect(player.send(.change(settings)).searches.count == 1)
    }

    @Test(arguments: [true, false])
    func aRequestWithoutResultIsNotRepeatedUntilTheQueueChanges(fails: Bool) {
        let player = infinite(songs("a", "b"))
        let request = player.effects.searches[0].number
        #expect(player.send(.songs(fails ? nil : [], request: request)).searches == [])
        #expect(player.wait(100).searches == [])
        #expect(player.send(.next).searches.count == 1)
    }

    @Test func anAnswerForAReplacedQueueIsDropped() {
        let player = infinite(songs("a"))
        let request = player.effects.searches[0].number
        let effects = player.send(.playList(songs("b"), startingAt: 0, shuffled: nil))
        #expect(effects.contains(.cancel(.songs)))
        #expect(effects.searches.count == 1)
        player.send(.songs([track("late")], request: request))
        #expect(player.queue == ["b"])
        _ = answer(player, "x")
        #expect(player.queue == ["b", "x"])
    }

    @Test func turningItOffCancelsAndRemovesSuggestionsAndTurningItOnAsksAgain() {
        let player = infinite(songs("a"))
        let first = player.effects.searches[0].number
        #expect(player.send(.change(settings(of: player, isInfinite: false))).contains(.cancel(.songs)))
        #expect(player.send(.change(settings(of: player, isInfinite: true))).searches.count == 1)
        player.send(.songs([track("expired")], request: first))
        #expect(player.queue == ["a"])
        _ = answer(player, "w", "x", "y", "z")
        #expect(player.queue == ["a", "w", "x", "y", "z"])
        player.send(.next)

        player.send(.change(settings(of: player, isInfinite: false)))
        #expect(player.queue == ["a", "w"], "The one that plays stays")
        #expect(player.phase == .loading)
        #expect(player.send(.change(settings(of: player, isInfinite: true))).searches.count == 1)
    }

    private func settings(of player: Player, isInfinite: Bool) -> PlayerSettings {
        var settings = player.state.settings
        settings.isInfinite = isInfinite
        return settings
    }

    // MARK: The queue ends first

    /// "a" ended before its songs arrived.
    private func waiting() -> Player {
        let player = infinite(songs("a"))
        player.wait(180)
        player.signal(.ended(at: 180))
        return player
    }

    @Test func playbackGoesOnWhenTheSongsArriveAfterTheEnd() {
        let player = waiting()
        #expect(player.state.awaitsSongs)
        #expect(!player.state.isPlaying)
        #expect(answer(player, "x", "y").loads.map(\.source) == [.original("x")])
        #expect(player.current == "x")
        #expect(!player.state.awaitsSongs)
    }

    @Test func nextOnTheLastEntryWaitsForTheSongsToo() {
        let player = infinite(songs("a"))
        player.send(.next)
        #expect(player.state.awaitsSongs)
        #expect(answer(player, "x").loads.map(\.source) == [.original("x")])
    }

    @Test func anEmptyAnswerEndsTheWait() {
        let player = waiting()
        #expect(answer(player).loads == [])
        #expect(!player.state.awaitsSongs)
        #expect(player.phase == .paused)
    }

    @Test(arguments: [
        PlayerEvent.pause, .seek(to: 30), .system(.outputLost), .system(.interruptionBegan), .remote(.stop),
    ])
    func whatTheListenerDoesEndsTheWait(event: PlayerEvent) {
        let player = waiting()
        player.send(event)
        #expect(!player.state.awaitsSongs)
        #expect(answer(player, "x").loads == [])
        #expect(player.queue == ["a", "x"])
        #expect(player.current == "a")
    }

    @Test func aStopTimerEndsTheWait() {
        let player = waiting()
        player.send(.sleep(minutes: 1))
        player.wait(60)
        #expect(answer(player, "x").loads == [])
        #expect(player.current == "a")
    }
}
