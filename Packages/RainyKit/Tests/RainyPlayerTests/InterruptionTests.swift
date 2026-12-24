import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

@MainActor
struct InterruptionTests {
    private func playing() -> Player {
        let player = Player()
        player.start(songs("a", "b"))
        player.wait(30)
        return player
    }

    @Test(arguments: [true, false])
    func playbackGoesOnAfterACallWhenTheSystemSaysSo(shouldResume: Bool) {
        let player = playing()
        player.send(.system(.interruptionBegan))
        #expect(player.phase == .paused)
        player.wait(60)
        let effects = player.send(.system(.interruptionEnded(shouldResume: shouldResume)))
        #expect(effects.contains(.play) == shouldResume)
        #expect(player.position == 30)
    }

    @Test func whatWasPausedBeforeACallStaysPaused() {
        let player = playing()
        player.send(.pause)
        player.wait(5)
        player.send(.system(.interruptionBegan))
        player.send(.system(.interruptionEnded(shouldResume: true)))
        #expect(player.phase == .paused)
    }

    @Test(arguments: [true, false])
    func whatTheListenerDidDuringTheCallCounts(pauses: Bool) {
        let player = playing()
        player.send(.system(.interruptionBegan))
        player.send(.play)
        if pauses { player.send(.pause) }
        #expect(player.send(.system(.interruptionEnded(shouldResume: true))) == [])
        #expect(player.state.isPlaying == !pauses)
    }

    @Test func anotherSongChosenDuringTheCallGoesOnAfterIt() {
        let player = playing()
        player.send(.system(.interruptionBegan))
        #expect(player.send(.next).loads == [])
        let effects = player.send(.system(.interruptionEnded(shouldResume: true)))
        #expect(effects.loads.map(\.source) == [.original("b")])
    }

    @Test func aStopTimerThatEndsDuringTheCallKeepsItPaused() {
        let player = playing()
        player.send(.sleep(minutes: 1))
        player.send(.system(.interruptionBegan))
        player.wait(120)
        player.send(.system(.interruptionEnded(shouldResume: true)))
        #expect(player.phase == .paused)
    }

    @Test func aCallDuringAReconnectEndsItAndPlaybackGoesOnAfterwards() {
        let player = playing()
        player.signal(.failed(.unreachable, at: 30))
        player.answer(.unreachable)
        #expect(player.send(.system(.interruptionBegan)).questions == [])
        #expect(player.wait(60).questions == [])
        #expect(player.send(.system(.interruptionEnded(shouldResume: true))).questions.count == 1)
        #expect(player.answer(.reachable).loads.first?.start == 30)
    }

    @Test func playbackStaysPausedWhenTheOutputGoesAway() {
        let player = playing()
        player.send(.system(.outputLost))
        #expect(player.phase == .paused)
        player.send(.system(.interruptionBegan))
        player.send(.system(.interruptionEnded(shouldResume: true)))
        #expect(player.phase == .paused)
    }

    @Test func aPauseWithoutAReasonCountsAsTheListeners() {
        let player = playing()
        player.signal(.paused(at: 29.5))
        #expect(player.phase == .paused)
        #expect(player.position == 29.5)
        player.wait(5)
        player.send(.system(.interruptionBegan))
        player.send(.system(.interruptionEnded(shouldResume: true)))
        #expect(player.phase == .paused)
    }

    @Test func theReasonForAPauseMayArriveRightAfterIt() {
        let player = playing()
        player.signal(.paused(at: 30))
        player.wait(0.2)
        player.send(.system(.interruptionBegan))
        player.send(.system(.interruptionEnded(shouldResume: true)))
        #expect(player.state.isPlaying)
    }
}
