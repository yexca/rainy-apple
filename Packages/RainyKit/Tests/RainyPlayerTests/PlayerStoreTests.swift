import Foundation
import Observation
import RainyModel
import Synchronization
import Testing
@testable import RainyPlayer

/// What `PlayerStore` adds to `PlayerState`: it runs the effects, brings the answers back, and publishes.
@MainActor
struct PlayerStoreTests {
    private let engine = FakeEngine()
    private let controls = FakeControls()
    private let services = FakeServices()
    private let time = ManualTime()

    private func store(
        archive: FakeArchive = FakeArchive(), _ change: (inout PlayerSettings) -> Void = { _ in }
    ) -> PlayerStore {
        var settings = PlayerSettings()
        change(&settings)
        return PlayerStore(
            engine: engine, controls: controls, services: services, archive: archive, settings: settings,
            time: time.source
        )
    }

    // MARK: Effects and events

    @Test func playingReachesTheEngineTheLockScreenAndTheServer() async {
        let store = store()
        store.play([track("a"), track("b")], startingAt: 1)
        #expect(engine.calls == [.load(.original("b"), start: 0), .setVolume(1)])
        #expect(store.phase == .loading)
        engine.signal(.playing(at: 0))
        #expect(store.phase == .playing)
        #expect(store.queue.names == ["a", "b"])
        #expect(store.currentIndex == 1)
        #expect(store.current?.name == "b")
        #expect(controls.shown?.title == "b")
        #expect(controls.shown?.isPlaying == true)
        await until { services.answered.contains(.nowPlaying("b")) }

        controls.onCommand?(.pause)
        #expect(engine.calls.last == .pause)
        #expect(!store.isPlaying)
        engine.onSystemEvent?(.interruptionBegan)
        #expect(store.phase == .paused)
    }

    @Test func anEventThatArrivesDuringAnotherOneWaitsItsTurn() {
        let store = store()
        engine.whenLoading = { [engine] in
            engine.whenLoading = {}
            engine.signal(.failed(.undecodable, at: 0))
        }
        store.play([track("a"), track("b")])
        let transcode = PlaybackSource.transcode("a", Transcode(format: .mp3, bitrate: 320), from: 0)
        #expect(engine.calls == [.load(.original("a"), start: 0), .setVolume(1), .load(transcode, start: 0)])
        #expect(store.current?.name == "a")
    }

    @Test func timeAloneMovesThePlayerOn() async {
        let store = store()
        store.play([track("a"), track("b")])
        engine.signal(.playing(at: 0))
        for _ in 1...161 { await time.advance(by: 1) }
        await until { engine.calls.contains(.preload(.original("b"))) }
        await until { services.answered.contains(.play("a")) }
        #expect(store.clock.position(at: time.now) == 161)
    }

    @Test func aRequestThatFailedIsAnAnswerToo() async {
        services.answer { $0.state = .unreachable }
        let store = store {
            $0.isInfinite = true
            $0.replayGain = .track
        }
        store.play([track("a")])
        store.next()
        #expect(store.awaitsSongs)
        await until { !store.awaitsSongs }
        store.play()
        engine.signal(.failed(.unreachable, at: 0))
        await until { store.phase == .reconnecting }
    }

    @Test func aLostNetworkIsShownUntilTheServerAnswers() async {
        services.answer {
            $0.state = .unreachable
            $0.files = ["b": URL(filePath: "/b.mp3")]
        }
        let store = store()
        #expect(!store.isOffline)
        #expect(store.hasNetwork)
        store.networkChanged(isAvailable: false)
        #expect(store.isOffline)
        #expect(!store.hasNetwork)
        await until { services.answered == [.check] }
        store.play([track("a"), track("b")])
        #expect(engine.calls == [.setVolume(1), .load(.file(URL(filePath: "/b.mp3")), start: 0)])
        #expect(store.notices.failure?.outcome == .needsConnection(store.queue[0]))

        services.answer { $0.state = .reachable }
        store.networkChanged(isAvailable: true)
        #expect(store.isOffline)
        #expect(store.hasNetwork, "A station does not need the server")
        await until { !store.isOffline }
    }

    @Test func aDownloadThatIsBrokenIsReported() {
        let file = URL(filePath: "/a.mp3")
        services.answer { $0.files = ["a": file] }
        let store = store()
        store.play([track("a")])
        engine.signal(.failed(.undecodable, at: 0))
        #expect(services.asked == [.brokenFile(file, "a")])
        #expect(engine.calls.last == .load(.original("a"), start: 0))
    }

    @Test func songsThatInfiniteModeFindsAreAdded() async {
        services.answer { $0.songs = [track("x"), track("y")] }
        let store = store { $0.isInfinite = true }
        store.play([track("a")])
        await until { store.queue.names == ["a", "x", "y"] }
        #expect(services.asked.contains(.songs(["a"])))
        store.setInfinite(false)
        #expect(store.queue.names == ["a"])
    }

    @Test func aQuestionNobodyWaitsForIsCancelled() async {
        let gate = Gate()
        services.answer { $0.gate = { $0 == .check ? gate : nil } }
        let store = store()
        store.play([track("a"), track("b")])
        engine.signal(.failed(.unreachable, at: 0))
        await until { services.asked.contains(.check) }
        store.pause()
        store.checkConnection()
        store.play()
        engine.signal(.playing(at: 0))
        engine.signal(.failed(.unreachable, at: 5))
        await until { services.asked.filter { $0 == .check }.count == 2 }
        gate.open()
        await until { engine.calls.last == .load(.original("a"), start: 5) }
        #expect(services.answered.filter { $0 == .check }.count == 1)
    }

    @Test func theAnswerToACancelledQuestionIsNotTakenForTheNextOne() async {
        let gate = Gate()
        services.answer {
            $0.bookmark = 600
            $0.gate = { $0 == .readBookmark("e") ? gate : nil }
        }
        let store = store()
        store.play([episode("e")])
        await until { services.asked == [.readBookmark("e")] }
        store.pause()
        store.play()
        await until { services.cancelled == [.readBookmark("e")] && services.asked.count == 2 }
        services.answer { $0.bookmark = 700 }
        gate.open()
        await until { !engine.calls.filter { $0 != .setVolume(1) }.isEmpty }
        #expect(engine.calls.last == .load(.original("e"), start: 700))
    }

    // MARK: Requests in their order

    @Test func anEpisodeIsReadAfterItsLastPositionHasArrived() async {
        let saving = Gate()
        services.answer {
            $0.bookmark = 600
            $0.gate = { if case .bookmark = $0 { saving } else { nil } }
        }
        let store = store()
        store.play([episode("e"), track("b")])
        await until { engine.calls.contains(.load(.original("e"), start: 600)) }
        engine.signal(.playing(at: 700))
        store.next()
        store.previous()
        await until { services.asked.contains(.bookmark(700, "e")) }
        #expect(services.asked.filter { $0 == .readBookmark("e") }.count == 1)
        saving.open()
        await until { services.asked.last == .readBookmark("e") }
        #expect(services.answered.contains(.bookmark(700, "e")))
    }

    @Test func changesToABookmarkArriveInTheirOrder() async {
        let first = Gate()
        services.answer { $0.gate = { $0 == .bookmark(100, "e") ? first : nil } }
        let store = store()
        store.play([episode("e")])
        await until { engine.ticket != nil }
        engine.signal(.playing(at: 100))
        store.pause()
        store.seek(to: 200)
        store.seek(to: 300)
        await until { services.asked.contains(.bookmark(100, "e")) }
        #expect(!services.asked.contains(.bookmark(200, "e")))
        first.open()
        await store.enterBackground()
        #expect(services.answered.suffix(3) == [.bookmark(100, "e"), .bookmark(200, "e"), .bookmark(300, "e")])
    }

    // MARK: Coming and going

    @Test func theQueueComesBackFromThisDeviceAlsoWithoutTheServer() async {
        let list = songs("a", "b")
        let place = ArchivedPlace(entry: list[1].id, position: 60, serverMarks: [])
        let store = store(archive: FakeArchive(ArchivedQueue(entries: list, originalOrder: nil, place: place)))
        await store.restore()
        #expect(store.queue == list)
        #expect(store.currentIndex == 1)
        #expect(store.clock.position(at: time.now) == 60)
        #expect(store.phase == .paused)
        #expect(engine.calls == [.setVolume(1)])
        #expect(services.asked == [.readQueue])
    }

    @Test func songsInsideAFileComeBackFromTheServer() async {
        let file = track("file", duration: 3600)
        services.answer {
            $0.queue = serverQueue([file, track("a"), file], current: 2, position: 660, segments: [1, 0, 2])
            $0.segments = ["file": [
                TrackSegment(position: 1, startMs: 0, endMs: 600_000, title: "First"),
                TrackSegment(position: 2, startMs: 600_000, endMs: 840_000, title: "Second"),
            ]]
        }
        let store = store()
        await store.restore()
        #expect(store.queue.map(\.title) == ["First", "a", "Second"])
        #expect(store.current?.title == "Second")
        #expect(store.clock.position(at: time.now) == 60)
        #expect(services.asked.filter { $0 == .segments("file") }.count == 1)
    }

    @Test func goingToTheBackgroundReturnsWhenEverythingIsSaved() async {
        let gate = Gate()
        services.answer { $0.gate = { if case .saveQueue = $0 { gate } else { nil } } }
        let archive = FakeArchive()
        let store = store(archive: archive)
        await store.restore()
        store.play([track("a")])
        let isDone = Mutex(false)
        let background = Task {
            await store.enterBackground()
            isDone.withLock { $0 = true }
        }
        await until { services.asked.contains(.saveQueue(["a"])) }
        #expect(!isDone.withLock { $0 })
        #expect(archive.now.queue?.entries.names == ["a"])
        #expect(archive.now.place?.entry == store.current?.id)
        gate.open()
        await background.value
        #expect(archive.now.flushes == 1)
    }

    @Test func signingOutSavesTheLastQueueAfterTheOneOnItsWayAndEndsEverything() async {
        let gate = Gate()
        services.answer { $0.gate = { $0 == .saveQueue(["a"]) ? gate : nil } }
        let archive = FakeArchive()
        let store = store(archive: archive)
        await store.restore()
        store.play([track("a")])
        engine.signal(.playing(at: 0))
        for _ in 1...11 { await time.advance(by: 1) }
        await until { services.asked.contains(.saveQueue(["a"])) }
        store.addToQueue([track("b")])
        let end = Task { await store.signOut() }
        await until { store.phase == .empty }
        // Time enough for a request that does not wait.
        for _ in 1...200 { await Task.yield() }
        #expect(!services.asked.contains(.saveQueue(["a", "b"])))
        gate.open()
        await end.value
        #expect(services.answered.last == .saveQueue(["a", "b"]))
        #expect(engine.calls.contains(.stop))
        #expect(controls.shown == nil)
        #expect(archive.now.isCleared)
        #expect(archive.now.queue == nil)
        #expect(engine.onSignal == nil)
        store.play([track("c")])
        #expect(store.queue.isEmpty)
    }

    @Test func aClosedPlayerKeepsItsQueueOnTheDevice() async {
        let archive = FakeArchive()
        let store = store(archive: archive)
        await store.restore()
        store.play([track("a")])
        engine.signal(.playing(at: 0))
        await store.close()
        #expect(archive.now.queue?.entries.names == ["a"])
        #expect(archive.now.flushes == 1)
        #expect(controls.shown == nil)
        #expect(controls.onCommand == nil)
        store.play([track("b")])
        #expect(store.queue.isEmpty)
    }

    @Test func aPlayerThatIsLetGoIsFreed() async {
        weak var released: PlayerStore?
        do {
            let store = store()
            store.play([track("a")])
            engine.signal(.playing(at: 0))
            released = store
        }
        await until { released == nil }
    }

    // MARK: What screens see

    /// Whether anything `read` depends on changes during `action`.
    private func changes(_ read: () -> Void, during action: () -> Void) -> Bool {
        let hasChanged = Mutex(false)
        withObservationTracking(read) { hasChanged.withLock { $0 = true } }
        action()
        return hasChanged.withLock { $0 }
    }

    @Test func aViewOfTheQueueIsNotDrawnAgainBecausePlaybackGoesOn() {
        let store = store()
        store.play([track("a"), track("b"), track("c")])
        let queue = { _ = (store.queue, store.isShuffled, store.repeatMode, store.settings, store.notices) }
        #expect(!changes(queue) {
            engine.signal(.playing(at: 0))
            store.seek(to: 50)
            engine.signal(.stalled(at: 50))
            store.pause()
            store.next()
            store.play()
            store.update([track("a")])
        })
        #expect(changes(queue) { store.addToQueue([track("d")]) })
    }

    @Test func theClockOnlyChangesWhenPlaybackStartsStopsOrJumps() async {
        let store = store()
        store.play([track("a"), track("b")])
        engine.signal(.playing(at: 0))
        let clock = { _ = (store.clock, store.phase, store.current, store.isPlaying) }
        let hasChanged = Mutex(false)
        withObservationTracking(clock) { hasChanged.withLock { $0 = true } }
        for _ in 1...30 { await time.advance(by: 1) }
        #expect(!hasChanged.withLock { $0 })
        #expect(store.clock.position(at: time.now) == 30)
        #expect(changes(clock) { store.seek(to: 10) })
    }

    @Test func everyChoiceIsInTheSettings() {
        let store = store()
        #expect(changes({ _ = store.settings }, during: { store.setRepeatMode(.all) }))
        store.setInfinite(true)
        store.setVolume(0.5)
        store.setMuted(true)
        #expect(store.repeatMode == .all)
        #expect(store.isInfinite)
        #expect(store.isMuted)
        store.setVolume(0.6)
        #expect(!store.isMuted, "Moving the slider unmutes")
        #expect(store.volume == 0.6)
        store.settings.quality = .kbps128
        store.settings.meteredQuality = .kbps192

        var expected = PlayerSettings()
        expected.repeatMode = .all
        expected.isInfinite = true
        expected.volume = 0.6
        expected.quality = .kbps128
        expected.meteredQuality = .kbps192
        #expect(store.settings == expected)
    }

    @Test func itIsKnownWhetherTheServerConverts() {
        let store = store()
        store.play([track("a")])
        #expect(store.conversion == nil)
        store.settings.quality = .kbps128
        #expect(store.conversion == nil, "It plays on as it is")
        store.play([track("b")])
        #expect(store.conversion == Transcode(format: .mp3, bitrate: 128))
    }

    @Test func activityOnlyMattersWhileItsTimerIsOn() {
        let store = store()
        store.noteActivity()
        #expect(store.stopTimer.awayAt == nil)
        store.settings.stopsWhenAway = true
        #expect(store.stopTimer.awayAt == time.now.date + 30 * 60)
        store.sleep(afterMinutes: 10)
        store.extendSleep(byMinutes: 5)
        #expect(store.stopTimer.sleep == .at(time.now.date + 15 * 60))
        store.cancelSleep()
        #expect(store.stopTimer.sleep == nil)
    }
}
