import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

struct RestoredQueueTests {
    private let a = track("a")
    private let b = track("b")

    @Test func songsThatAreGoneAreLeftOutAndTheRightCopyStaysCurrent() throws {
        let gone = track("missing") { $0.missing = true }
        var queue = serverQueue([a, gone, track("unknown"), b, a], current: 4, position: 12.5)
        queue.tracks = [a, gone, b]
        let restored = try #require(RestoredQueue(queue, segments: [:]))
        #expect(restored.entries.names == ["a", "b", "a"])
        #expect(restored.currentIndex == 2)
        #expect(restored.position == 12.5)
    }

    @Test func aSongThatOnlyTheServerLostStays() throws {
        let lost = track("lost") { $0.missing = true }
        let queue = serverQueue([a, lost, b], current: 1, position: 12.5)
        let restored = try #require(RestoredQueue(queue, segments: [:]) { $0 == "lost" })
        #expect(restored.entries.names == ["a", "lost", "b"])
        #expect(restored.currentIndex == 1)
        #expect(restored.position == 12.5)
    }

    @Test(arguments: [-1, 1, 9])
    func anIndexThatDoesNotFitFallsBackToTheFirstCopy(index: Int) throws {
        var queue = serverQueue([a, b, a], position: 7)
        queue.currentIndex = index
        let restored = try #require(RestoredQueue(queue, segments: [:]))
        #expect(restored.currentIndex == 0)
        #expect(restored.position == 7)
    }

    @Test func aPositionNeverMovesToAnotherSong() throws {
        var queue = serverQueue([track("gone"), b], position: 42)
        queue.tracks = [b]
        let restored = try #require(RestoredQueue(queue, segments: [:]))
        #expect(restored.currentIndex == 0)
        #expect(restored.position == 0)

        queue.tracks = []
        #expect(RestoredQueue(queue, segments: [:]) == nil)
    }

    @Test func segmentsComeBackAndTheirPositionCountsInTheFile() throws {
        let file = track("file", duration: 3600)
        let songs = [TrackSegment(position: 2, startMs: 600_000, endMs: 840_000, title: "Song")]
        let queue = serverQueue([file, file, file], current: 1, position: 660, segments: [0, 2, 5])
        let restored = try #require(RestoredQueue(queue, segments: ["file": songs]))
        #expect(restored.entries.map(\.title) == ["file", "Song"])
        #expect(restored.currentIndex == 1)
        #expect(restored.position == 60)
    }

    @Test func aPositionAtTheEndStartsOver() throws {
        let queue = serverQueue([a], position: 179.5)
        #expect(try #require(RestoredQueue(queue, segments: [:])).position == 0)
    }

    @Test func theQueueOfThisDeviceComesBackShuffled() throws {
        let entries = songs("c", "a", "b")
        let order = [entries[1], entries[2], entries[0]].map(\.id)
        let place = ArchivedPlace(entry: entries[1].id, position: 60, serverMarks: [])
        let restored = try #require(RestoredQueue(ArchivedQueue(entries: entries, originalOrder: order, place: place)))
        #expect(restored.currentIndex == 1)
        #expect(restored.position == 60)
        #expect(restored.originalOrder == order)
    }

    @Test func aPlaceOrAnOrderOfAnotherQueueIsIgnored() throws {
        let entries = songs("a", "b")
        let place = ArchivedPlace(entry: UUID(), position: 60, serverMarks: [])
        let archived = ArchivedQueue(entries: entries, originalOrder: [entries[0].id, UUID()], place: place)
        let restored = try #require(RestoredQueue(archived))
        #expect(restored.currentIndex == 0)
        #expect(restored.position == 0)
        #expect(restored.originalOrder == nil)
    }

    // MARK: What the server gets

    private func queue(_ entries: [QueueEntry], at index: Int) -> PlayQueue {
        var random = SeededGenerator(state: 1)
        var queue = PlayQueue()
        queue.replace(with: entries, startingAt: index, using: &random)
        return queue
    }

    @Test func stationsAreLeftOutOfWhatTheServerGets() {
        let update = ServerQueueUpdate(queue([station()] + songs("a") + [song()], at: 2), position: 60)
        #expect(update == ServerQueueUpdate(
            trackIds: ["a", "file"], segments: [0, 2], currentId: "file", currentIndex: 1, positionMs: 660_000
        ))
    }

    @Test func nothingIsSentWhileAStationPlaysOrBeyondTheLimit() {
        #expect(ServerQueueUpdate(queue(songs("a") + [station()], at: 1), position: 0) == nil)
        let many = (0...10_000).map { QueueEntry(track("\($0)")) }
        #expect(ServerQueueUpdate(queue(many, at: 0), position: 0) == nil)
        #expect(ServerQueueUpdate(queue(Array(many.dropLast()), at: 0), position: 0) != nil)
    }
}
