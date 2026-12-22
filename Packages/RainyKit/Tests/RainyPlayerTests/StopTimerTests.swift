import Foundation
import Testing
@testable import RainyPlayer

struct StopTimerTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private func after(_ minutes: Double) -> Date { start + minutes * 60 }

    @Test func aRunningSleepTimerIsMovedFromItsEndOrFromNow() {
        var timer = StopTimer()
        timer.sleep(minutes: 30, from: start)
        timer.extendSleep(minutes: 10, from: after(5))
        #expect(timer.sleep == .at(after(40)))
        timer.extendSleep(minutes: 10, from: after(50))
        #expect(timer.sleep == .at(after(60)))
    }

    @Test(arguments: [nil, StopTimer.Sleep.endOfEntry])
    func onlyATimeCanBeExtended(sleep: StopTimer.Sleep?) {
        var timer = StopTimer(sleep: sleep)
        timer.extendSleep(minutes: 10, from: start)
        #expect(timer.sleep == sleep)
    }

    @Test func activityStartsTheCountAgainButNotForAFewSeconds() {
        var timer = StopTimer()
        timer.noteActivity(awayAfter: 30, at: start)
        #expect(timer.awayAt == after(30))
        timer.noteActivity(awayAfter: 30, at: start + 4)
        #expect(timer.awayAt == after(30))
        timer.noteActivity(awayAfter: 30, at: after(10))
        #expect(timer.awayAt == after(40))
    }

    @Test func whateverIsDueFirstStopsPlayback() {
        var timer = StopTimer(awayAt: after(30))
        timer.sleep(minutes: 15, from: start)
        #expect(timer.deadline == after(15))
        #expect(timer.due(at: after(14)) == nil)
        #expect(timer.due(at: after(15)) == .sleep)
        timer.expire(.sleep)
        #expect(timer.sleep == nil)
        #expect(timer.deadline == after(30))
        #expect(timer.due(at: after(30)) == .away)
        timer.expire(.away)
        #expect(timer == StopTimer())
    }

    @Test func theEndOfAnEntryIsNoTimeOfDay() {
        let timer = StopTimer(sleep: .endOfEntry)
        #expect(timer.deadline == nil)
        #expect(timer.due(at: .distantFuture) == nil)
    }
}
