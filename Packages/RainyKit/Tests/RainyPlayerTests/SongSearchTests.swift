import RainyModel
import Testing
@testable import RainyPlayer

struct SongSearchTests {
    private func queue(_ entries: [QueueEntry], at index: Int) -> PlayQueue {
        var random = SeededGenerator(state: 1)
        var queue = PlayQueue()
        queue.replace(with: entries, startingAt: index, using: &random)
        return queue
    }

    @Test(arguments: [(0, false), (1, true), (3, true)])
    func asksWhenTwoOrFewerSongsAreLeft(index: Int, asks: Bool) {
        var search = SongSearch()
        let request = search.next(for: queue(songs("a", "b", "c", "d"), at: index))
        #expect((request != nil) == asks)
    }

    @Test func asksForNothingWhileAStationOrAnEpisodePlays() {
        var search = SongSearch()
        #expect(search.next(for: PlayQueue()) == nil)
        #expect(search.next(for: queue([station()], at: 0)) == nil)
        #expect(search.next(for: queue(songs("a") + [QueueEntry(episode("e"))], at: 1)) == nil)
        #expect(search.next(for: queue(songs("a") + [QueueEntry(episode("e"))], at: 0)) != nil)
    }

    @Test func theSameQueueIsNotAskedForTwice() {
        var search = SongSearch()
        let queue = queue(songs("a", "b", "c"), at: 1)
        let request = search.next(for: queue)
        #expect(search.next(for: queue) == nil)
        let finished = search.finish(request?.number ?? 0)
        #expect(finished)
        #expect(search.next(for: queue) == nil)

        var moved = queue
        _ = moved.moveToNext(wraps: false)
        #expect(search.next(for: moved)?.number == 2)
    }

    @Test func theSeedsAreTheLatestSongsUpToWhatTheListenerQueued() {
        let played = songs("a", "b", "c", "d", "e", "f", "g") + [suggestion("s")]
        #expect(SongSearch.seeds(of: queue(played, at: 6)) == ["c", "d", "e", "f", "g"])
        let chosen = songs("a", "b") + [suggestion("s")] + songs("mine")
        #expect(SongSearch.seeds(of: queue(chosen, at: 1)) == ["a", "b", "mine"])
    }

    @Test func seedsHaveNoStationsEpisodesOrRepeats() {
        let entries = songs("a") + [station(), QueueEntry(episode("e"))] + songs("a", "b")
        #expect(SongSearch.seeds(of: queue(entries, at: 4)) == ["a", "b"])
    }

    @Test func upToFiveHundredQueuedSongsAreExcluded() {
        let entries = (0..<600).map { QueueEntry(track("\($0)")) } + [station()] + songs("599")
        let excluded = SongSearch.excluded(by: queue(entries, at: 0))
        #expect(excluded.count == 500)
        #expect(excluded.first == "599")
        #expect(excluded.last == "100")
    }

    @Test func suggestionsAreMarkedAndHaveNothingTwice() {
        let long = track("long", duration: 3600)
        let found = [track("a"), track("x"), track("x"), long, track("y")]
        let new = queue(songs("a", "b"), at: 0).suggestions(from: found, rules: SkipRules(PlayerSettings()))
        #expect(new.names == ["x", "y"])
        #expect(new.allSatisfy { $0.isSuggestion })
    }
}
