import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// What the listener does, and what becomes of it.
@MainActor
struct PlaybackTests {
    // MARK: Playing a list

    @Test func aListStartsAtTheSongTheListenerTapped() {
        let player = Player()
        player.send(.playList(songs("a", "b", "c"), startingAt: 1, shuffled: nil))
        #expect(player.current == "b")
        #expect(player.effects.loads.map(\.source) == [.original("b")])
        #expect(player.phase == .loading)
        player.signal(.playing(at: 0))
        #expect(player.phase == .playing)
        #expect(player.wait(12).loads == [])
        #expect(player.position == 12)
    }

    @Test func aListPlayedAsAWholeStartsAtTheFirstSongOrAtRandomWhenShuffled() {
        let list = (0..<50).map { QueueEntry(track("\($0)")) }
        let player = Player()
        player.send(.playList(list, startingAt: nil, shuffled: nil))
        #expect(player.current == "0")
        player.send(.playList(list, startingAt: nil, shuffled: true))
        #expect(player.current != "0")
        #expect(player.state.queue.currentIndex == 0)
        player.send(.setShuffled(false))
        #expect(player.queue == list.names)
    }

    @Test func shuffleStaysAsItIsForTheNextList() {
        let player = Player()
        player.send(.playList(songs("a", "b", "c"), startingAt: 0, shuffled: true))
        player.send(.playList(songs("d", "e", "f"), startingAt: 2, shuffled: nil))
        #expect(player.state.queue.isShuffled)
        #expect(player.current == "f")
        player.send(.playList(songs("g"), startingAt: 0, shuffled: false))
        #expect(!player.state.queue.isShuffled)
    }

    @Test func anEmptyListLeavesTheQueueAlone() {
        let player = Player()
        player.start(songs("a"))
        #expect(player.send(.playList([], startingAt: nil, shuffled: nil)) == [])
        #expect(player.phase == .playing)
    }

    @Test func leftOutSongsAreReportedAndCanBePutBack() {
        let player = Player { $0.skipsLongTracks = true }
        let mix = QueueEntry(track("mix", duration: 3600))
        player.send(.playList([QueueEntry(track("a")), mix, QueueEntry(track("b"))], startingAt: 0, shuffled: nil))
        #expect(player.queue == ["a", "b"])
        #expect(player.state.notices.leftOut?.long == 1)
        #expect(player.send(.putBackLeftOutSongs).loads == [])
        #expect(player.queue == ["a", "mix", "b"])
        #expect(player.state.notices.leftOut == nil)
    }

    // MARK: Adding

    @Test(arguments: [true, false])
    func addingToAnEmptyQueueStartsPlayback(next: Bool) {
        let player = Player()
        player.send(next ? .playNext(songs("a", "b")) : .addToQueue(songs("a", "b")))
        #expect(player.current == "a")
        #expect(player.effects.loads.count == 1)
        #expect(player.send(next ? .playNext(songs("c")) : .addToQueue(songs("c"))).loads == [])
        #expect(player.queue == (next ? ["a", "c", "b"] : ["a", "b", "c"]))
    }

    @Test func addingToAnEmptyQueueStartsWithTheFirstSongAlsoWhenShuffling() {
        let player = Player()
        player.send(.setShuffled(true))
        let list = (0..<20).map { QueueEntry(track("\($0)")) }
        player.send(.addToQueue(list))
        #expect(player.current == "0")
        #expect(player.queue != list.names)
        player.send(.setShuffled(false))
        #expect(player.queue == list.names)
    }

    @Test func anEntryThatIsQueuedAlreadyComesInAsAnotherOne() {
        let list = songs("a", "b")
        let player = Player()
        player.send(.playList(list + list, startingAt: 0, shuffled: nil))
        player.send(.playNext(list))
        #expect(player.queue == ["a", "a", "b", "b", "a", "b"])
        #expect(Set(player.state.queue.entries.map(\.id)).count == 6)
        #expect(player.state.queue.current == list[0])
    }

    // MARK: Moving on

    @Test func nextIgnoresRepeatOne() {
        let player = Player { $0.repeatMode = .one }
        player.start(songs("a", "b"))
        #expect(player.send(.next).loads.map(\.source) == [.original("b")])
        player.send(.next)
        #expect(player.current == "b")
        #expect(player.phase == .paused, "Repeat-one does not wrap")
    }

    @Test func afterTheLastEntryPlaybackStopsAtItsStartOrWraps() {
        let player = Player()
        player.start(songs("a", "b"), at: 1)
        player.wait(60)
        #expect(player.send(.next).contains(.stop))
        #expect(player.current == "b")
        #expect(player.position == 0)
        #expect(player.phase == .paused)

        player.change { $0.repeatMode = .all }
        player.send(.play)
        player.signal(.playing(at: 0))
        #expect(player.send(.next).loads.map(\.source) == [.original("a")])
    }

    @Test(arguments: [(3.0, "a"), (3.5, "b")])
    func previousRestartsTheEntryAfterThreeSeconds(played: TimeInterval, expected: String) {
        let player = Player()
        player.start(songs("a", "b"), at: 1)
        player.wait(played)
        let effects = player.send(.previous)
        #expect(player.current == expected)
        #expect(player.position == 0)
        #expect(effects.contains(.seek(to: 0)) == (expected == "b"))
    }

    @Test func previousOnTheFirstEntryRestartsItOrWraps() {
        let player = Player()
        player.start(songs("a", "b"))
        player.wait(2)
        #expect(player.send(.previous).contains(.seek(to: 0)))
        player.change { $0.repeatMode = .all }
        player.send(.previous)
        #expect(player.current == "b")
    }

    @Test func previousLeavesAStationAtOnce() {
        let player = Player()
        player.start(songs("a") + [station()], at: 1)
        player.wait(100)
        player.send(.previous)
        #expect(player.current == "a")
    }

    @Test func movingOnKeepsPlayingOrPaused() {
        let player = Player()
        player.start(songs("a", "b", "c"))
        player.send(.pause)
        #expect(player.send(.next).contains(.stop))
        #expect(player.phase == .paused)
        player.send(.previous)
        #expect(player.current == "a")
        #expect(player.effects.loads.count == 1)
        #expect(player.send(.play).loads.map(\.source) == [.original("a")])
    }

    @Test func tappingAnEntryPlaysItAlsoWhenPaused() {
        let list = songs("a", "b", "c")
        let player = Player()
        player.start(list)
        player.wait(30)
        player.send(.pause)
        #expect(player.send(.jump(to: list[0].id)).contains(.play), "The current one just goes on")
        #expect(player.position == 30)
        player.send(.pause)
        #expect(player.send(.jump(to: list[2].id)).loads.map(\.source) == [.original("c")])
        #expect(player.position == 0)
        #expect(player.send(.jump(to: UUID())) == [])
    }

    @Test func anEntryThatEndsIsFollowedByTheNextOrByItself() {
        let player = Player()
        player.start(songs("a", "b"))
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [.original("b")])
        player.signal(.playing(at: 0))
        player.change { $0.repeatMode = .one }
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [.original("b")])
        #expect(player.position == 0)

        player.change { $0.repeatMode = .off }
        player.signal(.playing(at: 0))
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads == [])
        #expect(player.current == "b")
        #expect(player.phase == .paused)
        #expect(player.position == 0)
    }

    @Test func theLastEntryIsFollowedByTheFirstWithRepeatAll() {
        let player = Player { $0.repeatMode = .all }
        player.start(songs("a", "b"), at: 1)
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [.original("a")])
    }

    // MARK: Editing

    @Test(arguments: [true, false])
    func removingTheCurrentEntryMovesOnAndKeepsPlayingOrPaused(isPlaying: Bool) {
        let list = songs("a", "b", "c")
        let player = Player()
        player.start(list, at: 1)
        if !isPlaying { player.send(.pause) }
        let effects = player.send(.remove([list[1].id]))
        #expect(player.current == "c")
        #expect(effects.loads.count == (isPlaying ? 1 : 0))
        #expect(effects.contains(.stop) != isPlaying)
        player.send(.remove([list[2].id]))
        #expect(player.current == "a")
    }

    @Test func editsAroundTheCurrentEntryDoNotDisturbIt() {
        let list = songs("a", "b", "c", "d")
        let player = Player()
        player.start(list, at: 1)
        player.wait(10)
        let before = player.effects.count
        player.send(.remove([list[0].id]))
        player.send(.move([list[3].id], before: list[1].id))
        player.send(.setShuffled(true))
        player.send(.setShuffled(false))
        player.send(.clearUpcoming)
        player.send(.update([track("b") { $0.starredAt = Date(timeIntervalSince1970: 1) }]))
        #expect(player.effects[before...].allSatisfy { if case .archive = $0 { true } else { false } })
        #expect(player.queue == ["d", "b"])
        #expect(player.position == 10)
        #expect(player.phase == .playing)
    }

    @Test func clearingTheQueueStopsEverything() {
        let player = Player()
        player.start(songs("a", "b"))
        let effects = player.send(.clearQueue)
        #expect(effects.contains(.stop))
        #expect(effects.contains(.show(nil)))
        #expect(effects.contains(.clearArchive))
        #expect(player.phase == .empty)
        #expect(player.send(.clearQueue) == [])
        #expect(player.send(.play) == [])
        #expect(player.send(.next) == [])
    }

    // MARK: Position

    @Test func theClockStandsStillWithoutSound() {
        let player = Player()
        player.start(songs("a"))
        player.wait(10)
        player.signal(.stalled(at: 10))
        #expect(player.phase == .loading)
        player.wait(2)
        #expect(player.position == 10)
        player.signal(.playing(at: 10))
        player.wait(5)
        player.send(.pause)
        player.wait(100)
        #expect(player.position == 15)
        #expect(player.send(.play).contains(.play))
        player.wait(1)
        #expect(player.position == 15, "The engine has not said that there is sound")
        player.signal(.playing(at: 14.9))
        player.wait(1)
        #expect(player.position == 15.9)
    }

    @Test func thePositionDoesNotRunPastTheEnd() {
        let player = Player()
        player.start(songs("a"))
        player.wait(200)
        #expect(player.position == 180)
    }

    @Test func aSeekMovesTheLoadedEntryAndIsLimitedToIt() {
        let player = Player()
        player.start(songs("a"))
        #expect(player.send(.seek(to: 90)).contains(.seek(to: 90)))
        #expect(player.position == 90)
        #expect(player.phase == .loading)
        player.signal(.playing(at: 90.2))
        #expect(player.position == 90.2)
        #expect(player.send(.seek(to: 500)).contains(.seek(to: 179)))
        #expect(player.send(.seek(to: -5)).contains(.seek(to: 0)))
        #expect(player.send(.seek(to: .nan)).contains { if case .seek = $0 { true } else { false } } == false)
    }

    @Test func aPausedSeekMovesTheEngineWithoutPlaying() {
        let player = Player()
        player.start(songs("a"))
        player.send(.pause)
        #expect(player.send(.seek(to: 90)).contains(.seek(to: 90)))
        #expect(player.phase == .paused)
        #expect(player.wait(60).questions == [])
        player.send(.play)
        player.signal(.playing(at: 90))
        #expect(player.position == 90)
    }

    @Test func aStationCannotBeSought() {
        let player = Player()
        player.start([station()])
        player.wait(100)
        #expect(player.send(.seek(to: 10)) == [])
        #expect(player.position == 100)
    }

    // MARK: Songs inside a file

    @Test func aSongInsideAFileIsLoadedAndShownInItsOwnTime() {
        let player = Player()
        player.start([song()] + songs("b"))
        let request = player.effects.loads[0]
        #expect(request.source == .original("file"))
        #expect(request.start == 600)
        #expect(request.end == 840)
        #expect(request.fileDuration == 3600)
        #expect(player.position == 0)
        player.wait(60)
        #expect(player.send(.seek(to: 90)).contains(.seek(to: 690)))
        #expect(player.effects.shown.last??.duration == 240)
        #expect(player.effects.shown.last??.position == 90)
        player.signal(.playing(at: 690))
        player.wait(150)
        #expect(player.signal(.ended(at: 840)).loads.map(\.source) == [.original("b")])
    }

    @Test func theLastSongOfAFilePlaysToTheEndOfTheFile() {
        let file = track("file", duration: 840)
        let player = Player()
        player.start([song(inside: file)])
        #expect(player.effects.loads[0].end == nil)
    }

    // MARK: The lock screen

    @Test func theLockScreenHearsOfChangesOnly() {
        let player = Player()
        player.start(songs("a", "b"))
        #expect(player.effects.shown.map { $0?.isPlaying } == [false, true])
        #expect(player.wait(100).shown == [])

        let jump = player.send(.seek(to: 20)).shown
        #expect(jump.map { $0?.position } == [20])
        #expect(jump.map { $0?.isPlaying } == [false])
        #expect(player.signal(.playing(at: 20)).shown.map { $0?.isPlaying } == [true])
        #expect(player.send(.pause).shown.map { $0?.isPlaying } == [false])
        #expect(player.send(.next).shown.map { $0?.title } == ["b"])
        #expect(player.send(.update([track("b") { $0.title = "B" }])).shown.map { $0?.title } == ["B"])
    }

    @Test func aStationHasNoLengthOnTheLockScreen() {
        let player = Player()
        player.start([station("Jazz")])
        let info = player.effects.shown.last ?? nil
        #expect(info?.title == "Jazz")
        #expect(info?.duration == nil)
        #expect(info?.isPlaying == true)
    }

    @Test func theLockScreensButtonsDoWhatTheAppsDo() {
        let player = Player()
        player.start(songs("a", "b"))
        player.wait(30)
        player.send(.remote(.pause))
        #expect(player.phase == .paused)
        player.send(.remote(.togglePlayPause))
        #expect(player.phase == .loading)
        player.send(.remote(.seek(to: 50)))
        #expect(player.position == 50)
        player.send(.remote(.stop))
        #expect(player.phase == .paused)
        #expect(player.position == 0)
        player.send(.remote(.play))
        player.send(.remote(.next))
        #expect(player.current == "b")
        player.send(.remote(.previous))
        #expect(player.current == "a")
    }
}
