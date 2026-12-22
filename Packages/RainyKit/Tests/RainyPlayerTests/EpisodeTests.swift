import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

struct EpisodeBookmarkTests {
    private func bookmark(duration: TimeInterval = 1680) throws -> EpisodeBookmark {
        try #require(EpisodeBookmark(QueueEntry(episode("e", duration: duration)), heard: 0))
    }

    @Test func onlyEpisodesHaveOne() {
        #expect(EpisodeBookmark(QueueEntry(track("a")), heard: 0) == nil)
        #expect(EpisodeBookmark(song(inside: episode("e")), heard: 0) == nil)
        #expect(EpisodeBookmark(station(), heard: 0) == nil)
    }

    @Test(arguments: [
        (600, 1680, 600), (5.5, 1680, 5.5), (600, 0, 600),
        (nil, 1680, nil), (5, 1680, nil), (1650, 1680, nil), (1670, 1680, nil), (.nan, 1680, nil),
    ] as [(TimeInterval?, TimeInterval, TimeInterval?)])
    func anEpisodeGoesOnWhereItIsWorthIt(stored: TimeInterval?, duration: TimeInterval, start: TimeInterval?) throws {
        var bookmark = try bookmark(duration: duration)
        #expect(bookmark.needsReading)
        let result = bookmark.read(stored)
        #expect(result == start)
        #expect(!bookmark.needsReading)
    }

    @Test(arguments: [
        (at: 612.3, saved: .some(612.3)), (3, .some(nil)), (1651, .some(nil)), (1649, .some(1649)),
        // Within a second of what is stored.
        (300.9, nil), (301.1, .some(301.1)),
    ] as [(at: TimeInterval, saved: TimeInterval??)])
    func aPositionIsSavedOrTheBookmarkRemoved(at position: TimeInterval, saved: TimeInterval??) throws {
        var bookmark = try bookmark()
        _ = bookmark.read(300)
        bookmark.play()
        let result = bookmark.save(position, heard: 0)
        #expect(result == saved)
    }

    @Test func whatIsRemovedIsNotRemovedAgain() throws {
        var bookmark = try bookmark()
        _ = bookmark.read(nil)
        bookmark.play()
        let result = bookmark.save(2, heard: 0)
        #expect(result == nil)
        #expect(bookmark.finish() == nil)
    }

    @Test func nothingIsSavedOverABookmarkNobodyCouldRead() throws {
        var bookmark = try bookmark()
        let unplayed = bookmark.save(0, heard: 0)
        #expect(unplayed == nil)
        bookmark.place()
        let placed = bookmark.save(700, heard: 0)
        #expect(placed == nil)
        bookmark.play()
        let atStart = bookmark.save(3, heard: 0)
        #expect(atStart == nil)
        let later = bookmark.save(20, heard: 0)
        #expect(later == .some(20))
    }

    @Test func aFailedSaveIsRepeated() throws {
        var bookmark = try bookmark()
        _ = bookmark.read(nil)
        bookmark.play()
        _ = bookmark.save(100, heard: 0)
        bookmark.saveFailed()
        let again = bookmark.save(100, heard: 0)
        #expect(again == .some(100))
    }
}

struct EpisodeProgressTests {
    private func episode(_ id: String, plays: Int = 0, duration: TimeInterval = 1680) -> Track {
        track(id, duration: duration) { $0.playCount = plays }
    }

    @Test func aBookmarkMeansStartedAndAPlayWithoutOneMeansPlayed() {
        #expect(EpisodeProgress(of: episode("a", plays: 1), bookmark: nil) == .played)
        #expect(EpisodeProgress(of: episode("a"), bookmark: nil) == .new)
        #expect(EpisodeProgress(of: episode("a", plays: 1), bookmark: 420) == .started(fraction: 0.25, remaining: 1260))
        #expect(EpisodeProgress(of: episode("a", duration: 0), bookmark: 60) == .started(fraction: 0, remaining: 0))
    }

    @Test func aShowGoesOnAtTheFirstUnfinishedEpisode() {
        let show = [episode("e1", plays: 2), episode("e2", plays: 1), episode("e3"), episode("e4")]
        #expect(EpisodeProgress.indexToContinue(show, bookmarks: [:]) == 2)
        #expect(EpisodeProgress.indexToContinue(show, bookmarks: ["e2": 90]) == 1)
        #expect(EpisodeProgress.indexToContinue(Array(show.prefix(2)), bookmarks: [:]) == 0)
        #expect(EpisodeProgress.indexToContinue([], bookmarks: [:]) == nil)
    }
}
