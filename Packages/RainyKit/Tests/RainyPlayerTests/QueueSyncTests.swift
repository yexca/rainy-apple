import RainyModel
import Testing
@testable import RainyPlayer

struct QueueSyncTests {
    private var sync = QueueSync()

    init() { sync.isEnabled = true }

    private func update(_ position: Double, _ tracks: Track.ID...) -> ServerQueueUpdate {
        let tracks = tracks.isEmpty ? ["song"] : tracks
        return ServerQueueUpdate(
            trackIds: tracks, segments: tracks.map { _ in 0 }, currentId: tracks[0], currentIndex: 0,
            positionMs: Int64(position * 1000)
        )
    }

    private mutating func next(_ queue: ServerQueueUpdate?, heard: Double = 0, at now: Double) -> ServerQueueUpdate? {
        sync.next({ queue }, heard: heard, at: now)
    }

    @Test mutating func changesWaitForTenQuietSeconds() {
        sync.change(at: 0)
        #expect(next(update(0), at: 9) == nil)
        sync.change(at: 9)
        #expect(next(update(0), at: 18) == nil)
        #expect(next(update(0), at: 19) == update(0))
        #expect(next(update(0), at: 60) == nil)
    }

    @Test mutating func nothingIsSentBeforeTheStartLookedAtTheServer() {
        sync.isEnabled = false
        sync.change(at: 0)
        #expect(next(update(0), at: 20) == nil)
        sync.isEnabled = true
        #expect(next(update(0), at: 20) == update(0))
    }

    @Test mutating func aSmallStepIsOnlySentAfterASeek() {
        sync.adopt(update(85))
        sync.change(at: 0)
        #expect(next(update(87), at: 10) == nil)
        sync.change(at: 20, sought: true)
        #expect(next(update(87), at: 30) == update(87))
    }

    @Test mutating func theSamePlaceIsNotSentAgainEvenAfterASeek() {
        sync.adopt(update(85))
        sync.change(at: 0, sought: true)
        #expect(next(update(85), at: 10) == nil)
    }

    @Test mutating func playbackKeepsThePositionFresh() {
        sync.progress(heard: 29, at: 29)
        #expect(next(update(29), heard: 29, at: 29) == nil)
        sync.progress(heard: 30, at: 30)
        #expect(next(update(30), heard: 30, at: 30) == update(30))
    }

    @Test(arguments: [true, false])
    mutating func aSaveThatComesDueWaitsForTheOneOnItsWay(arrived: Bool) {
        sync.adopt(update(85))
        sync.change(at: 0, sought: true)
        sync.flush(at: 0)
        #expect(next(update(87), at: 0) == update(87))

        sync.change(at: 1, sought: true)
        sync.flush(at: 1)
        #expect(next(update(85), at: 1) == nil)
        let last = update(85)
        let sent = sync.finish(success: arrived, next: { last })
        #expect(sent == last)
    }

    @Test mutating func aFailureWaitsForTheNextChangeOrTick() {
        sync.change(at: 0)
        #expect(next(update(0), at: 10) != nil)
        let queue = update(0)
        let sent = sync.finish(success: false, next: { queue })
        #expect(sent == nil)
        #expect(sync.dueAt == nil)
        sync.progress(heard: 30, at: 40)
        #expect(next(update(0), heard: 30, at: 40) == update(0))
    }

    @Test mutating func theLastSaveReplacesOneThatIsOnItsWay() {
        sync.adopt(update(0))
        sync.change(at: 0)
        #expect(next(update(50), at: 10) == update(50))
        // Back where it was, but the server is about to hear otherwise.
        sync.change(at: 11)
        let queue = update(0)
        let sent = sync.last { queue }
        #expect(sent == queue)
    }

    @Test mutating func aQueueTheServerCannotKeepStaysUnsaved() {
        sync.change(at: 0)
        #expect(next(nil, at: 10) == nil)
        sync.flush(at: 11)
        #expect(next(update(0), at: 11) == update(0))
    }

    @Test mutating func theMarksCoverWhatTheServerMayHave() {
        let (first, second, third) = (update(0), update(50), update(100))
        for (queue, arrived) in [(first, true), (second, false), (third, false)] {
            sync.change(at: 0)
            sync.flush(at: 0)
            _ = next(queue, at: 0)
            _ = sync.finish(success: arrived, next: { nil })
        }
        #expect(sync.marks == [QueueMark(first), QueueMark(third)])
    }

    @Test func aMarkIsTheSameForTheQueueTheServerSendsBack() {
        let (a, b) = (track("a"), track("b"))
        var answer = serverQueue([a, b, a], current: 2, position: 61.234, segments: [0, 2, 0])
        var sent = ServerQueueUpdate(
            trackIds: ["a", "b", "a"], segments: [0, 2, 0], currentId: "a", currentIndex: 2, positionMs: 61_234
        )
        #expect(QueueMark(answer) == QueueMark(sent))
        sent.currentIndex = 0
        #expect(QueueMark(answer) != QueueMark(sent))
        answer.positionMs += 1
        #expect(QueueMark(answer) != QueueMark(sent))
    }
}
