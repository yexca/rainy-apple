import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// The queue on the server and on this device, and how it comes back.
@MainActor
struct SavedQueueTests {
    private let a = track("a")
    private let b = track("b")

    /// A player after its start: nothing on this device, and nothing on the server.
    private func started() -> Player {
        let player = Player()
        player.send(.deviceQueue(nil))
        player.send(.serverQueue(nil))
        return player
    }

    private func archived(
        _ entries: [QueueEntry], at index: Int = 0, position: TimeInterval = 0, marks: [QueueMark] = []
    ) -> ArchivedQueue {
        let place = ArchivedPlace(entry: entries[index].id, position: position, serverMarks: marks)
        return ArchivedQueue(entries: entries, originalOrder: nil, place: place)
    }

    private func content(_ queue: ServerQueue) -> ServerQueueContent { ServerQueueContent(queue: queue, segments: [:]) }

    // MARK: Saving to the server

    @Test func changesReachTheServerAfterTenQuietSeconds() {
        let player = started()
        player.start(songs("a", "b"))
        #expect(player.wait(5).savedQueues == [])
        player.send(.addToQueue(songs("c")))
        #expect(player.wait(9.9).savedQueues == [])
        let saved = player.wait(0.2).savedQueues
        #expect(saved.map(\.trackIds) == [["a", "b", "c"]])
        #expect(saved.first?.currentIndex == 0)
        #expect(saved.first?.positionMs == 15_000)
    }

    @Test func thePositionIsSavedEveryThirtySecondsOfPlayback() {
        let player = started()
        player.start([QueueEntry(track("a", duration: 600))])
        #expect(player.wait(10).savedQueues.count == 1)
        player.send(.serverQueueSaved(true))
        #expect(player.wait(29.9).savedQueues == [])
        #expect(player.wait(0.2).savedQueues.map(\.positionMs) == [40_000])
        player.send(.serverQueueSaved(true))
        player.signal(.stalled(at: 40))
        for _ in 1...30 {
            player.wait(2)
            player.signal(.received)
        }
        #expect(player.effects.savedQueues.count == 2)
    }

    @Test func whatIsUnsavedIsSentWhenTheAppGoesToTheBackground() {
        let player = started()
        player.start(songs("a"))
        player.wait(2)
        #expect(player.send(.enteredBackground).savedQueues.map(\.positionMs) == [2000])
        player.send(.serverQueueSaved(true))
        player.wait(20)
        #expect(player.send(.enteredBackground).savedQueues.map(\.positionMs) == [22_000])
    }

    @Test func aPausedSeekIsSavedEvenWhenItIsSmall() {
        let player = Player()
        player.send(.deviceQueue(archived(songs("song"), position: 85)))
        player.send(.serverQueue(nil))
        #expect(player.send(.enteredBackground).savedQueues == [], "It is as it was")
        player.send(.seek(to: 87))
        #expect(player.send(.enteredBackground).savedQueues.map(\.positionMs) == [87_000])
    }

    @Test func aFailedSaveIsRepeatedByTheNextChangeOrTick() {
        let player = started()
        player.start([QueueEntry(track("a", duration: 600))])
        #expect(player.wait(10).savedQueues.count == 1)
        player.send(.serverQueueSaved(false))
        #expect(player.wait(29).savedQueues == [])
        #expect(player.wait(2).savedQueues.count == 1)
    }

    @Test func nothingIsSentWhileAStationPlays() {
        let player = started()
        player.start(songs("a") + [station()] + songs("b"), at: 1)
        #expect(player.wait(600).savedQueues == [])
        player.send(.next)
        #expect(player.wait(10).savedQueues.map(\.trackIds) == [["a", "b"]])
    }

    @Test func anEmptyQueueIsSavedToo() {
        let player = started()
        player.start(songs("a"))
        player.wait(10)
        player.send(.serverQueueSaved(true))
        player.send(.clearQueue)
        #expect(player.wait(10).savedQueues.map(\.trackIds) == [[]])
    }

    // MARK: Coming back

    @Test func theQueueOfThisDeviceComesBackPausedWhereItWas() {
        let list = songs("a", "b")
        let player = Player()
        let effects = player.send(.deviceQueue(archived(list, at: 1, position: 60)))
        #expect(player.state.queue.entries == list)
        #expect(player.current == "b")
        #expect(player.position == 60)
        #expect(player.phase == .paused)
        #expect(effects.loads == [])
        #expect(effects.shown.map { $0?.position } == [60])
        #expect(player.send(.play).loads.first?.start == 60)
    }

    @Test func aRestoredQueueIsNotSentBackUntilSomethingChanges() {
        let player = Player { $0.isInfinite = true }
        player.send(.serverQueue(content(serverQueue([a, b], position: 60))))
        #expect(player.current == "a")
        #expect(player.position == 60)
        let effects = player.wait(600)
        #expect(effects.savedQueues == [])
        #expect(effects.searches == [], "Suggestions would change it")
        #expect(player.send(.enteredBackground).savedQueues == [])
        #expect(!player.send(.addToQueue(songs("c"))).searches.isEmpty)
        #expect(player.wait(10).savedQueues.map(\.trackIds) == [["a", "b", "c"]])
    }

    @Test func anEmptyServerQueueChangesNothing() {
        let player = Player()
        player.send(.deviceQueue(nil))
        player.send(.serverQueue(content(serverQueue([], current: nil))))
        #expect(player.phase == .empty)
        #expect(player.state.notices.serverQueue == nil)
    }

    @Test func whatTheListenerPlaysBeforeTheAnswersArriveStays() {
        let player = Player()
        player.start(songs("x"))
        player.send(.deviceQueue(archived(songs("a", "b"))))
        player.send(.serverQueue(content(serverQueue([a, b]))))
        #expect(player.queue == ["x"])
        #expect(player.phase == .playing)
        #expect(player.state.notices.serverQueue?.count == 2)
    }

    // MARK: Another app's queue

    @Test func aQueueThatThisDeviceSavedIsNotOffered() throws {
        let player = started()
        player.start(songs("a", "b"))
        let first = try #require(player.wait(10).savedQueues.first)
        player.send(.serverQueueSaved(true))
        // This one reaches the server, but the answer is lost.
        let second = try #require(player.wait(30).savedQueues.first)
        player.send(.serverQueueSaved(false))
        player.wait(6)
        let place = try #require(player.effects.places.last)
        let list = player.state.queue.entries

        for saved in [first, second] {
            var queue = serverQueue([a, b])
            queue.positionMs = saved.positionMs
            let next = Player()
            next.send(.deviceQueue(ArchivedQueue(entries: list, originalOrder: nil, place: place)))
            next.send(.serverQueue(content(queue)))
            #expect(next.state.notices.serverQueue == nil)
            #expect(next.position == place.position)
        }
    }

    @Test func aQueueThatAnotherAppSavedIsOfferedAndCanBeTaken() {
        let player = Player()
        player.send(.deviceQueue(archived(songs("a"), position: 60)))
        var queue = serverQueue([b, a], current: 1, position: 30)
        queue.changedBy = "Other App"
        player.send(.serverQueue(content(queue)))
        #expect(player.queue == ["a"])
        let offer = player.state.notices.serverQueue
        #expect(offer?.changedBy == "Other App")
        #expect(offer?.count == 2)
        #expect(offer?.current.name == "a")

        player.start(songs("x"))
        let effects = player.send(.takeServerQueue)
        #expect(effects.contains(.stop))
        #expect(player.queue == ["b", "a"])
        #expect(player.current == "a")
        #expect(player.position == 30)
        #expect(player.phase == .paused)
        #expect(player.state.notices.serverQueue == nil)
        #expect(player.wait(60).savedQueues == [], "The server has it")
    }

    @Test func aDismissedOfferIsGone() {
        let player = Player()
        player.send(.deviceQueue(archived(songs("a"))))
        player.send(.serverQueue(content(serverQueue([b]))))
        player.send(.dismiss(.serverQueue))
        #expect(player.state.notices.serverQueue == nil)
        player.send(.takeServerQueue)
        #expect(player.queue == ["a"])
    }

    @Test func anOfferThatWouldChangeNothingIsNotMade() {
        let player = Player()
        player.send(.deviceQueue(archived(songs("a", "b"), at: 1, position: 60)))
        player.send(.serverQueue(content(serverQueue([a, b], current: 1, position: 61))))
        #expect(player.state.notices.serverQueue == nil)
    }

    // MARK: On this device

    @Test func theQueueIsOnlyWrittenWhenItChangesAndThePlaceEveryFiveSeconds() {
        let player = started()
        let list = songs("a", "b")
        player.start(list)
        func queues(_ effects: some Sequence<PlayerEffect>) -> Int {
            effects.filter { if case .archive = $0 { true } else { false } }.count
        }
        #expect(queues(player.effects) == 1)
        #expect(player.effects.places.last?.entry == list[0].id)
        let effects = player.wait(20)
        #expect(queues(effects) == 0)
        #expect(effects.places.map(\.position).filter { $0.truncatingRemainder(dividingBy: 5) == 0 }.count == 4)
        #expect(player.send(.pause).places.map(\.position) == [20])
        #expect(player.wait(60).places.map(\.position) == [], "Nothing moves")
        #expect(player.send(.seek(to: 50)).places.map(\.position) == [50])
        let next = player.send(.next)
        #expect(next.places.map(\.entry) == [list[1].id])
        #expect(queues(next) == 0)
        #expect(queues(player.send(.remove([list[0].id]))) == 1)
    }

    // MARK: The end

    @Test func signingOutSavesStopsAndForgetsEverything() {
        let player = started()
        player.start(songs("a"))
        player.wait(10)
        player.send(.addToQueue(songs("b")))
        let effects = player.send(.close(forgetsQueue: true))
        #expect(effects.savedQueues.map(\.trackIds) == [["a", "b"]], "Also while a save is on its way")
        #expect(effects.contains(.stop))
        #expect(effects.contains(.show(nil)))
        #expect(effects.contains(.clearArchive))
        #expect(player.phase == .empty)
        #expect(player.state.secondsUntilNextStep == nil)
        #expect(player.send(.playList(songs("c"), startingAt: 0, shuffled: nil)) == [])
    }

    @Test func closingLeavesTheQueueWhereItWasForTheNextPlayer() {
        let player = started()
        let list = songs("a", "b")
        player.start(list, at: 1)
        player.wait(13)
        let effects = player.send(.close(forgetsQueue: false))
        #expect(effects.savedQueues.map(\.positionMs) == [13_000])
        #expect(effects.places.map(\.entry) == [list[1].id])
        #expect(effects.places.map(\.position) == [13])
        #expect(!effects.contains(.clearArchive))
        #expect(effects.contains(.stop))
        #expect(effects.contains(.show(nil)))
        #expect(player.phase == .empty)
        #expect(player.send(.play) == [])
    }

    @Test func closingBeforeTheQueueCameBackDoesNotLoseIt() {
        let player = Player()
        #expect(player.send(.close(forgetsQueue: false)).allSatisfy { $0 != .clearArchive })
        #expect(player.send(.deviceQueue(ArchivedQueue(entries: songs("a"), originalOrder: nil))) == [])
        #expect(player.phase == .empty)
    }
}
