import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

@MainActor
struct LoadingTests {
    // MARK: Nothing loads while paused

    @Test func aPausedPlayerLoadsNothing() {
        let list = songs("a", "b", "c")
        let player = Player { $0.preloadsNext = true }
        player.start(list)
        player.wait(170)
        player.send(.pause)
        let before = player.effects.count
        player.send(.next)
        player.send(.seek(to: 60))
        player.send(.previous)
        player.send(.next)
        player.send(.seek(to: 60))
        player.change { $0.quality = .kbps128 }
        player.wait(3600)
        let effects = player.effects[before...]
        #expect(effects.loads == [])
        #expect(effects.preloads == [])
        #expect(!effects.contains(.play))

        let load = player.send(.play).loads.first
        #expect(load?.source.isTranscode == true)
        #expect(load?.start == 60)
    }

    @Test func pausingBeforeTheFirstSoundKeepsTheLoad() {
        let player = Player()
        player.send(.playList(songs("a"), startingAt: 0, shuffled: nil))
        #expect(player.send(.pause).contains(.pause))
        #expect(player.signal(.playing(at: 0)) == [.pause], "It started before the engine heard of the pause")
        #expect(player.phase == .paused)
        #expect(player.wait(60) == [])
        let effects = player.send(.play)
        #expect(effects.contains(.play))
        #expect(effects.loads == [])
    }

    // MARK: The source

    @Test func theSourceFollowsTheSettings() {
        let player = Player(localFile: { $0 == "a" ? URL(filePath: "/a.mp3") : nil })
        player.change { $0.quality = .kbps192 }
        player.start(songs("a", "b"))
        player.send(.next)
        let transcode = Transcode(format: player.state.settings.transcodeFormat, bitrate: 192)
        #expect(player.effects.loads.map(\.source) == [
            .file(URL(filePath: "/a.mp3")), .transcode("b", transcode, from: 0),
        ])
    }

    @Test func theQualityFollowsTheNetworkFromTheNextLoadOn() {
        let player = Player { $0.meteredQuality = .kbps128 }
        let saving = Transcode(format: .mp3, bitrate: 128)
        player.send(.networkChanged(isAvailable: true))
        player.start(songs("a", "b", "c", "d"))
        let leaving = player.send(.networkChanged(isAvailable: true, isMetered: true))
        #expect(leaving.loads == [])
        #expect(player.phase == .playing)
        #expect(player.state.conversion == nil, "It goes on as it was loaded")

        #expect(player.send(.next).loads.map(\.source) == [.transcode("b", saving, from: 0)])
        #expect(player.state.conversion == saving)
        player.send(.networkChanged(isAvailable: true))
        #expect(player.state.conversion == saving)
        #expect(player.send(.next).loads.map(\.source) == [.original("c")])
        #expect(player.state.conversion == nil)
    }

    @Test func theQualityStaysWhileThereIsNoNetwork() {
        let player = Player { $0.meteredQuality = .kbps128 }
        player.send(.networkChanged(isAvailable: true, isMetered: true))
        player.send(.networkChanged(isAvailable: false))
        // The server may be on the same machine.
        player.answer(.reachable)
        player.send(.playList(songs("a"), startingAt: 0, shuffled: nil))
        #expect(player.effects.loads.map(\.source.isTranscode) == [true])
    }

    @Test func whatWouldBePlayedIsKnownBeforeItIsLoaded() {
        let player = Player()
        #expect(player.state.conversion == nil)
        player.start(songs("a", "b"))
        player.send(.pause)
        player.send(.next)
        #expect(player.state.conversion == nil)
        player.change { $0.quality = .kbps192 }
        #expect(player.state.conversion == Transcode(format: .mp3, bitrate: 192))
        player.send(.playList([station()], startingAt: 0, shuffled: nil))
        #expect(player.state.conversion == nil)
    }

    @Test func aFileTheEngineCannotPlayIsTranscoded() {
        let player = Player(canPlay: { $0.suffix != "ape" })
        player.send(.playList([QueueEntry(track("a") { $0.suffix = "ape" })], startingAt: 0, shuffled: nil))
        #expect(player.effects.loads.first?.source.isTranscode == true)
    }

    @Test func aTranscodeStartsWhereItIsNeeded() {
        let player = Player { $0.quality = .kbps128 }
        player.start([song()])
        player.send(.pause)
        player.send(.seek(to: 90))
        #expect(player.effects.contains(.seek(to: 690)))
        player.signal(.failed(.unreachable, at: 690))
        let load = player.send(.play).loads.first
        guard case .transcode("file", _, from: 690) = load?.source else {
            Issue.record("\(String(describing: load))")
            return
        }
        #expect(load?.start == 690)
    }

    // MARK: Preload

    private func preloading(_ entries: [QueueEntry], _ change: (inout PlayerSettings) -> Void = { _ in }) -> Player {
        let player = Player {
            $0.preloadsNext = true
            change(&$0)
        }
        player.start(entries)
        return player
    }

    @Test func theNextEntryIsPreloadedTwentySecondsBeforeTheEnd() {
        let player = preloading(songs("a", "b"))
        #expect(player.wait(159.9).preloads == [])
        let preloads = player.wait(0.2).preloads
        #expect(preloads.map(\.source) == [.original("b")])
        #expect(player.wait(15).preloads == [])

        player.wait(4.9)
        let ended = player.signal(.ended(at: 180))
        #expect(ended.loads == [])
        #expect(!ended.contains(.stop))
        #expect(player.current == "b")
        #expect(player.ticket == preloads[0].ticket)
        #expect(player.phase == .loading)
        player.signal(.playing(at: 0))
        #expect(player.phase == .playing)
        #expect(player.wait(160).preloads == [], "There is no third entry")
    }

    @Test func aSeekNearTheEndPreloadsAsSoonAsThereIsSound() {
        let player = preloading(songs("a", "b"))
        #expect(player.send(.seek(to: 170)).preloads == [])
        #expect(player.signal(.playing(at: 170)).preloads.count == 1)
        // Going back does not throw it away: it is still what plays next.
        #expect(!player.send(.seek(to: 10)).contains(.cancelPreload))
        player.signal(.playing(at: 10))
        #expect(player.wait(165).preloads == [])
    }

    @Test func repeatOnePreloadsTheSameEntryAgain() {
        let player = preloading(songs("a", "b")) { $0.repeatMode = .one }
        #expect(player.wait(160).preloads.map(\.source) == [.original("a")])
        player.wait(20)
        #expect(player.signal(.ended(at: 180)).loads == [])
        player.signal(.playing(at: 0))
        #expect(player.current == "a")
        #expect(player.wait(160).preloads.map(\.source) == [.original("a")])
    }

    @Test func nothingIsPreloadedAroundAStationAnEpisodeOrTheEndOfTheQueue() {
        #expect(preloading(songs("a")).wait(179).preloads == [])
        #expect(preloading(songs("a") + [station()]).wait(179).preloads == [])
        #expect(preloading([station()] + songs("a")).wait(1000).preloads == [])
        #expect(preloading(songs("a") + [QueueEntry(episode("e"))]).wait(179).preloads == [])
        #expect(preloading(songs("a", "b")) { $0.preloadsNext = false }.wait(179).preloads == [])
        let stopping = preloading(songs("a", "b"))
        stopping.send(.setSleep(.endOfEntry))
        #expect(stopping.wait(179).preloads == [])
    }

    @Test(arguments: PreloadChange.all)
    func whateverChangesWhatPlaysNextChangesThePreload(change: PreloadChange) {
        let list = songs("a", "b", "c", "d")
        let player = preloading(list)
        #expect(player.wait(165).preloads.map(\.source) == [.original("b")])
        let effects = player.send(change.event(list, player.state.settings))
        #expect(effects.contains(.cancelPreload))
        #expect(effects.preloads.map(\.source) == change.preloads)
        #expect(player.phase == .playing)
    }

    @Test func anotherNetworkKeepsThePreload() {
        let player = preloading(songs("a", "b")) { $0.meteredQuality = .kbps128 }
        player.wait(165)
        let effects = player.send(.networkChanged(isAvailable: true, isMetered: true))
        #expect(!effects.contains(.cancelPreload))
        #expect(effects.preloads == [])
        // The listener's own change counts.
        let changed = player.change { $0.quality = .kbps192 }
        #expect(changed.contains(.cancelPreload))
        #expect(changed.preloads.map(\.source) == [.transcode("b", Transcode(format: .mp3, bitrate: 128), from: 0)])
    }

    struct PreloadChange: CustomTestStringConvertible, Sendable {
        let testDescription: String
        /// What is preloaded instead.
        let preloads: [PlaybackSource]
        let event: @Sendable ([QueueEntry], PlayerSettings) -> PlayerEvent

        init(
            _ description: String, _ preloads: [PlaybackSource] = [],
            event: @escaping @Sendable ([QueueEntry], PlayerSettings) -> PlayerEvent
        ) {
            testDescription = description
            self.preloads = preloads
            self.event = event
        }

        static func setting(
            _ description: String, _ preloads: [PlaybackSource] = [],
            _ change: @escaping @Sendable (inout PlayerSettings) -> Void
        ) -> Self {
            Self(description, preloads) { _, settings in
                var settings = settings
                change(&settings)
                return .change(settings)
            }
        }

        static let all = [
            Self("play next", [.original("x")]) { _, _ in .playNext(songs("x")) },
            Self("remove", [.original("c")]) { list, _ in .remove([list[1].id]) },
            Self("move", [.original("d")]) { list, _ in .move([list[3].id], before: list[1].id) },
            Self("clear upcoming") { _, _ in .clearUpcoming },
            Self("stop at the end") { _, _ in .setSleep(.endOfEntry) },
            setting("repeat one", [.original("a")]) { $0.repeatMode = .one },
            setting("preload off") { $0.preloadsNext = false },
            setting("quality", [.transcode("b", Transcode(format: .mp3, bitrate: 128), from: 0)]) {
                $0.quality = .kbps128
            },
        ]
    }

    @Test func aFailedPreloadIsNotRepeatedAndTheEntryLoadsInItsTurn() {
        let player = preloading(songs("a", "b"))
        let ticket = player.wait(165).preloads[0].ticket
        #expect(player.send(.signal(ticket, .failed(.unreachable, at: 0))) == [])
        let effects = player.wait(15)
        #expect(effects.preloads == [])
        #expect(effects.questions == [])
        #expect(player.failure == nil)
        #expect(player.phase == .playing)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [.original("b")])
    }

    @Test func aPreloadThatCannotBeDecodedIsTranscodedInItsTurn() {
        let player = preloading(songs("a", "b"))
        let ticket = player.wait(165).preloads[0].ticket
        player.send(.signal(ticket, .failed(.undecodable, at: 0)))
        #expect(player.signal(.ended(at: 180)).loads.first?.source.isTranscode == true)
    }

    @Test func theEngineMayHaveMovedOnToAPreloadThatIsDroppedTooLate() {
        let list = songs("a", "b", "c")
        let player = preloading(list)
        let dropped = player.wait(179.9).preloads[0].ticket
        // The engine went on to "b", but its signals are still on their way.
        let chosen = player.send(.remove([list[1].id])).preloads
        #expect(chosen.map(\.source) == [.original("c")])
        #expect(player.signal(.ended(at: 180)).loads == [])
        #expect(player.send(.signal(dropped, .playing(at: 0))).loads.map(\.source) == [.original("c")])
        #expect(player.current == "c")
    }

    @Test func anEntryThatEndsDuringAJumpBackPlaysFromThere() {
        let player = preloading(songs("a", "b"))
        player.wait(179.9)
        player.send(.seek(to: 30))
        let load = player.signal(.ended(at: 180)).loads.first
        #expect(load?.source == .original("a"))
        #expect(load?.start == 30)
        #expect(player.current == "a")
    }

    @Test func aSignalThatAJumpHasOvertakenIsCorrectedByTheNextOne() {
        let player = preloading(songs("a", "b"))
        player.send(.seek(to: 90))
        player.signal(.playing(at: 5))
        player.signal(.playing(at: 90))
        #expect(player.position == 90)
    }

    @Test func pausingKeepsThePreload() {
        let player = preloading(songs("a", "b"))
        player.wait(165)
        #expect(!player.send(.pause).contains(.cancelPreload))
        player.send(.play)
        player.signal(.playing(at: 165))
        #expect(player.wait(15).preloads == [])
        #expect(player.signal(.ended(at: 180)).loads == [])
    }

    // MARK: Radio

    @Test func aStationPlaysLiveAndIsUnloadedByAPause() {
        let player = Player()
        player.start([station()])
        let url = URL(string: "https://radio.example/station")!
        #expect(player.effects.loads.map(\.source) == [.radio(url)])
        player.wait(50)
        #expect(player.send(.pause).contains(.stop))
        #expect(player.send(.play).loads.map(\.source) == [.radio(url)])
        player.signal(.playing(at: 0))
        #expect(player.position == 0)
    }

    @Test func aStationWithoutAnAddressIsSkipped() {
        let nowhere = QueueEntry(RadioStation(id: "x", name: "x", streamUrl: ""))
        let player = Player()
        player.send(.playList([nowhere] + songs("a"), startingAt: 0, shuffled: nil))
        #expect(player.current == "a")
        #expect(player.failure == .skipped(nowhere))
    }
}
