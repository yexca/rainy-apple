import RainyModel
import Testing
@testable import RainyPlayer

struct PlayQueueTests {
    private var random = SeededGenerator(state: 7)

    private mutating func queue(_ entries: [QueueEntry], at index: Int = 0, shuffled: Bool = false) -> PlayQueue {
        var queue = PlayQueue()
        queue.replace(with: entries, startingAt: index, shuffled: shuffled, using: &random)
        return queue
    }

    // MARK: Moving on

    @Test(arguments: [(wraps: false, moves: false, index: 1), (true, true, 0)])
    mutating func nextStopsAtTheEndOrWraps(wraps: Bool, moves: Bool, index: Int) {
        var queue = queue(songs("a", "b"), at: 1)
        let moved = queue.moveToNext(wraps: wraps)
        #expect(moved == moves)
        #expect(queue.currentIndex == index)
    }

    @Test(arguments: [(wraps: false, moves: false, index: 0), (true, true, 1)])
    mutating func previousStopsAtTheStartOrWraps(wraps: Bool, moves: Bool, index: Int) {
        var queue = queue(songs("a", "b"))
        let moved = queue.moveToPrevious(wraps: wraps)
        #expect(moved == moves)
        #expect(queue.currentIndex == index)
    }

    @Test mutating func aLoneEntryFollowsItselfWhenItWraps() {
        let queue = queue(songs("a"))
        #expect(queue.next(wraps: false) == nil)
        #expect(queue.next(wraps: true)?.name == "a")
    }

    // MARK: Adding

    @Test mutating func playNextGoesRightAfterTheCurrentEntry() {
        var queue = queue(songs("a", "b", "c"), at: 1)
        queue.insertNext(songs("x", "y"))
        #expect(queue.entries.names == ["a", "b", "x", "y", "c"])
        #expect(queue.current?.name == "b")
    }

    @Test mutating func addedSongsGoBeforeTheFirstUpcomingSuggestion() {
        var queue = queue([suggestion("s0")] + songs("a", "b") + [suggestion("s1"), suggestion("s2")], at: 1)
        queue.append(songs("x"))
        #expect(queue.entries.names == ["s0", "a", "b", "x", "s1", "s2"])

        var later = queue
        _ = later.moveTo(queue.entries[4].id)
        later.append(songs("y"))
        #expect(later.entries.names == ["s0", "a", "b", "x", "s1", "y", "s2"])
    }

    @Test mutating func withoutSuggestionsAddedSongsGoToTheEnd() {
        var queue = queue([suggestion("s0")] + songs("a", "b"), at: 1)
        queue.append(songs("x"))
        #expect(queue.entries.names == ["s0", "a", "b", "x"])
    }

    // MARK: Removing and moving

    @Test(arguments: [
        (removed: [0], current: "c"), ([2], "d"), ([2, 3], "e"), ([2, 3, 4], "b"), ([4], "c"), ([0, 1, 2], "d"),
    ])
    mutating func removingKeepsTheCurrentEntryOrTakesTheOneInItsPlace(removed: [Int], current: String) {
        var queue = queue(songs("a", "b", "c", "d", "e"), at: 2)
        queue.remove(Set(removed.map { queue.entries[$0].id }))
        #expect(queue.current?.name == current)
        #expect(queue.entries.count == 5 - removed.count)
    }

    @Test mutating func removingEverythingLeavesNoCurrentEntry() {
        var queue = queue(songs("a", "b"))
        queue.remove(Set(queue.entries.map(\.id)))
        #expect(queue.entries.isEmpty)
        #expect(queue.currentIndex == nil)
    }

    @Test(arguments: [
        (moved: [0], target: 3, order: "bcaed"), ([3], 0, "eabcd"), ([2], nil, "abedc"), ([1, 3], 0, "beacd"),
        // Dropped on one of its own: it stays before what comes after them.
        ([1, 2], 1, "abced"), ([2], 2, "abced"), ([4], 4, "abced"),
    ] as [(moved: [Int], target: Int?, order: String)])
    mutating func movedEntriesGoBeforeTheTarget(moved: [Int], target: Int?, order: String) {
        // The entries at 3 and 4 are "e" and "d", so that the order of the list and of the names differ.
        var queue = queue(songs("a", "b", "c", "e", "d"), at: 2)
        queue.move(Set(moved.map { queue.entries[$0].id }), before: target.map { queue.entries[$0].id })
        #expect(queue.entries.names.joined() == order)
        #expect(queue.current?.name == "c")
    }

    @Test mutating func clearingWhatComesNextKeepsWhatPlayed() {
        var queue = queue(songs("a", "b", "c", "d"), at: 1)
        queue.removeUpcoming()
        #expect(queue.entries.names == ["a", "b"])
        #expect(queue.current?.name == "b")
    }

    @Test mutating func onlySuggestionsThatHaveNotPlayedAreRemoved() {
        var queue = queue([suggestion("s0")] + songs("a") + [suggestion("s1")] + songs("b"), at: 1)
        queue.removeUpcoming { $0.isSuggestion }
        #expect(queue.entries.names == ["s0", "a", "b"])
    }

    // MARK: Shuffle

    @Test mutating func shuffleStartsWithTheCurrentEntryAndCanBeUndone() {
        let list = songs("a", "b", "c", "d", "e", "f", "g", "h")
        var queue = queue(list, at: 3)
        queue.shuffle(using: &random)
        #expect(queue.currentIndex == 0)
        #expect(queue.current == list[3])
        #expect(queue.entries.map(\.id) != list.map(\.id))
        #expect(Set(queue.entries.map(\.id)) == Set(list.map(\.id)))

        queue.unshuffle()
        #expect(queue.entries == list)
        #expect(queue.currentIndex == 3)
    }

    @Test mutating func editsWhileShuffledApplyToBothOrders() {
        let list = songs("a", "b", "c", "d") + [suggestion("s")]
        var queue = queue(list, at: 1, shuffled: true)
        queue.insertNext(songs("x"))
        queue.append(songs("y"))
        queue.remove([list[2].id])
        queue.unshuffle()
        #expect(queue.entries.names == ["a", "b", "x", "d", "y", "s"])
        #expect(queue.current?.name == "b")
    }

    @Test mutating func movingWhileShuffledLeavesTheOriginalOrderAlone() {
        let list = songs("a", "b", "c", "d")
        var queue = queue(list, shuffled: true)
        queue.move([list[3].id], before: list[0].id)
        #expect(queue.entries.first == list[3])
        queue.unshuffle()
        #expect(queue.entries == list)
    }

    @Test mutating func shuffleStaysOnWithoutEntries() {
        var queue = queue(songs("a"), shuffled: true)
        queue.clear()
        #expect(queue.isShuffled)
    }

    // MARK: Updates

    @Test mutating func updatedTracksKeepTheirEntries() {
        let file = track("file", duration: 3600)
        let list = [QueueEntry(track("a")), QueueEntry(file), song(inside: file), QueueEntry(track("a"))]
        var queue = queue(list)
        let revision = queue.revision
        queue.update(["a": track("a") { $0.rating = 5 }, "file": track("file", duration: 3600) { $0.rating = 3 }])
        #expect(queue.entries.map(\.id) == list.map(\.id))
        #expect(queue.entries.map { $0.track?.rating } == [5, 3, 3, 5])
        #expect(queue.entries[2].title == "Song")
        #expect(queue.revision != revision)
    }

    @Test mutating func anUpdateWithoutNewsChangesNothing() {
        var queue = queue(songs("a", "b"))
        let revision = queue.revision
        queue.update(["a": track("a"), "z": track("z")])
        #expect(queue.revision == revision)
    }
}
