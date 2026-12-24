import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// The table of failures in `docs/playback.md`, and what surrounds it.
@MainActor
struct RecoveryTests {
    /// "a" plays at 73 seconds.
    private func playing(_ entries: [QueueEntry] = songs("a", "b", "c"), for seconds: TimeInterval = 73) -> Player {
        let player = Player()
        player.start(entries)
        player.wait(seconds)
        return player
    }

    // MARK: The session

    @Test func aRefusedSessionStopsAndKeepsThePosition() {
        let player = playing()
        let effects = player.signal(.failed(.unauthorized, at: 73))
        #expect(effects.questions == [])
        #expect(player.failure == .signedOut)
        #expect(player.current == "a")
        #expect(player.position == 73)
        #expect(player.phase == .paused)
    }

    @Test func aServerThatSaysTheSessionIsOverStopsPlayback() {
        let player = playing()
        player.signal(.failed(.unreachable, at: 73))
        #expect(player.answer(.signedOut).loads == [])
        #expect(player.failure == .signedOut)
        #expect(player.phase == .paused)
        #expect(player.position == 73)
        #expect(player.wait(600).questions == [])
    }

    // MARK: The file

    @Test(arguments: [EngineFailure.forbidden, .missing])
    func aFileThatIsForbiddenOrGoneIsSkippedWhenTheServerAnswers(failure: EngineFailure) {
        let player = playing()
        let effects = player.signal(.failed(failure, at: 73))
        #expect(effects.questions.count == 1)
        #expect(effects.loads == [])
        #expect(player.answer(.reachable).loads.map(\.source) == [.original("b")])
        #expect(player.failure == .skipped(player.state.queue.entries[0]))
        #expect(player.phase == .loading)
    }

    /// Some answer 404 or 503 while the server behind them restarts.
    @Test(arguments: [EngineFailure.forbidden, .missing, .busy])
    func aProxyInFrontOfAServerThatIsDownCostsNoSong(failure: EngineFailure) {
        let player = playing()
        func failForGood() {
            for _ in 1...(failure == .busy ? 4 : 1) {
                player.signal(.failed(failure, at: 73))
                player.wait(5)
            }
        }
        failForGood()
        player.answer(.unreachable)
        #expect(player.phase == .reconnecting)
        player.wait(1)
        #expect(player.answer(.reachable).loads.first?.start == 73)
        #expect(player.failure == nil)

        failForGood()
        #expect(player.current == "a", "The server starts with a clean record")
        player.answer(.reachable)
        #expect(player.current == "b")
    }

    @Test func anOriginalThatCannotBeDecodedIsTranscodedWhereItWasAndThenSkipped() {
        let player = playing()
        let load = player.signal(.failed(.undecodable, at: 73)).loads.first
        #expect(load?.source == .transcode("a", Transcode(format: .mp3, bitrate: 320), from: 73))
        #expect(load?.start == 73)
        #expect(player.failure == nil)

        player.signal(.failed(.undecodable, at: 73))
        #expect(player.current == "b")
        // From now on it is known.
        #expect(player.send(.previous).loads.first?.source.isTranscode == true)
    }

    @Test(arguments: [EngineFailure.missing, .undecodable])
    func aDownloadThatIsNoGoodIsReplacedByTheServersFile(failure: EngineFailure) {
        let player = Player(localFile: { _ in URL(filePath: "/a.mp3") })
        player.start(songs("a", "b"))
        #expect(player.signal(.failed(failure, at: 10)).loads.map(\.source) == [.original("a")])
        #expect(player.signal(.failed(.undecodable, at: 10)).loads.first?.source.isTranscode == true)
        #expect(player.current == "a")
    }

    // MARK: The transcoder is busy

    @Test func aBusyTranscoderIsTriedAgainEveryFiveSecondsAndThenSkipped() {
        let player = Player { $0.quality = .kbps128 }
        player.start(songs("a", "b"))
        for _ in 1...3 {
            #expect(player.signal(.failed(.busy, at: 0)).loads == [])
            #expect(player.phase == .loading)
            #expect(player.wait(4.9).loads == [])
            #expect(player.wait(0.2).loads.count == 1)
            #expect(player.current == "a")
        }
        player.signal(.failed(.busy, at: 0))
        player.answer(.reachable)
        #expect(player.current == "b")
    }

    @Test func soundEndsTheCountOfBusyTries() {
        let player = Player { $0.quality = .kbps128 }
        player.start(songs("a", "b"))
        for _ in 1...5 {
            player.signal(.failed(.busy, at: 0))
            player.wait(5)
            player.signal(.playing(at: 0))
        }
        #expect(player.current == "a")
        #expect(player.phase == .playing)
    }

    // MARK: The connection

    @Test func aBrokenStreamAsksTheServerAndIsLoadedAgainWhereItWas() {
        let player = playing()
        let effects = player.signal(.failed(.unreachable, at: 72.5))
        #expect(effects.questions.count == 1)
        #expect(effects.loads == [])
        #expect(player.phase == .loading, "It may be nothing")
        let load = player.answer(.reachable).loads.first
        #expect(load?.source == .original("a"))
        #expect(load?.start == 72.5)
        #expect(player.failure == nil)
    }

    @Test(arguments: [(9.0, "b"), (11, "a")])
    func aStreamThatBreaksAgainIsSkippedUnlessItPlayedOn(played: TimeInterval, expected: String) {
        let player = playing()
        player.signal(.failed(.unreachable, at: 73))
        player.answer(.reachable)
        player.signal(.playing(at: 73))
        player.wait(played)
        player.signal(.failed(.unreachable, at: 73 + played))
        player.answer(.reachable)
        #expect(player.current == expected)
    }

    @Test func aSilentStallIsLoadedAgainThreeTimesAndThenSkipped() {
        let player = playing()
        #expect(player.signal(.stalled(at: 73)).questions == [])
        #expect(player.wait(2.9).questions == [])
        #expect(player.wait(0.2).questions.count == 1)
        for _ in 1...3 {
            #expect(player.answer(.reachable).loads.first?.start == 73)
            #expect(player.wait(14.9).questions == [])
            #expect(player.wait(0.2).questions.count == 1)
        }
        player.answer(.reachable)
        #expect(player.current == "b")
    }

    @Test func dataDuringAStallRestartsItsWait() {
        let player = playing()
        player.signal(.stalled(at: 73))
        for _ in 1...20 {
            #expect(player.wait(2).questions == [])
            player.signal(.received)
        }
        #expect(player.wait(3.1).questions.count == 1)
    }

    @Test func aLoadHasFifteenSecondsFromItsLastDataOn() {
        let player = Player()
        player.send(.playList(songs("a"), startingAt: 0, shuffled: nil))
        player.wait(14)
        player.signal(.received)
        #expect(player.wait(14.9).questions == [])
        #expect(player.wait(0.2).questions.count == 1)
    }

    @Test(arguments: [true, false])
    func aSeekAndPlayingAgainHaveFifteenSecondsToo(seeks: Bool) {
        let player = playing()
        if seeks {
            player.send(.seek(to: 10))
            // The engine says so for every seek that has to wait.
            player.signal(.stalled(at: 10))
        } else {
            player.send(.pause)
            player.send(.play)
        }
        #expect(player.wait(14.9).questions == [])
        #expect(player.wait(0.2).questions.count == 1)
    }

    @Test func aServerThatIsAwayIsAskedLessAndLessOften() throws {
        let player = playing()
        player.signal(.failed(.unreachable, at: 73))
        #expect(player.phase == .loading)
        for longest in [1.0, 2, 4, 8, 15, 15, 15] {
            let before = player.now.uptime
            #expect(player.answer(.unreachable).questions == [])
            #expect(player.phase == .reconnecting)
            let delay = try #require(player.state.secondsUntilNextStep)
            #expect((longest / 2...longest).contains(delay))
            #expect(player.wait(delay + 0.001).questions.count == 1)
            #expect(player.now.uptime - before <= longest + 0.001)
        }
        #expect(player.current == "a")
        #expect(player.position == 73)
        #expect(player.effects.loads.count == 1, "Nothing is loaded while the server is away")

        #expect(player.answer(.reachable).loads.first?.start == 73)
        player.signal(.playing(at: 73))
        #expect(player.wait(60).questions == [], "A server that answers is left alone")
    }

    @Test func aServerThatWasAwayLeavesACleanRecord() {
        let player = playing()
        player.signal(.failed(.unreachable, at: 73))
        player.answer(.reachable)
        player.signal(.failed(.unreachable, at: 73))
        player.answer(.unreachable)
        player.wait(1)
        player.answer(.reachable)
        #expect(player.current == "a")
        player.signal(.failed(.unreachable, at: 73))
        #expect(player.answer(.reachable).loads.count == 1, "Its one more try is there again")
        #expect(player.current == "a")
        player.signal(.failed(.unreachable, at: 73))
        player.answer(.reachable)
        #expect(player.current == "b")
    }

    @Test func aSeekWhileWaitingDecidesWherePlaybackGoesOn() {
        let player = playing([song()] + songs("b"), for: 30)
        player.signal(.failed(.unreachable, at: 630))
        player.answer(.unreachable)
        player.send(.seek(to: 90))
        player.change { $0.quality = .kbps128 }
        player.wait(1)
        let load = player.answer(.reachable).loads.first
        #expect(load?.source == .transcode("file", Transcode(format: .mp3, bitrate: 128), from: 690))
        #expect(player.position == 90)
    }

    @Test func aHintThatTheConnectionIsBackAsksAtOnceButNeverTwice() {
        let player = playing()
        #expect(player.send(.connectionMayBeBack).questions.count == 1)
        #expect(player.answer(.reachable) == [], "Nothing waits")
        player.signal(.failed(.unreachable, at: 73))
        #expect(player.send(.connectionMayBeBack).questions == [])
        for _ in 1...5 { player.answer(.unreachable) }
        #expect(player.send(.connectionMayBeBack).questions.count == 1)
        #expect(player.send(.connectionMayBeBack).questions == [])
        #expect(player.wait(60).questions == [], "It waits for the answer")
    }

    // MARK: Radio

    @Test func aStationIsSkippedAtOnceWhenTheServerAnswers() {
        let player = playing([station()] + songs("b"), for: 500)
        player.signal(.failed(.unreachable, at: 500))
        player.answer(.reachable)
        #expect(player.current == "b")
    }

    /// The server's silence says little about the station, so the station is asked as well.
    @Test func aStationIsWaitedForWhileTheServerIsAway() {
        let player = playing([station()] + songs("b"), for: 500)
        player.signal(.failed(.unreachable, at: 500))
        #expect(player.answer(.unreachable).loads.count == 1)
        player.signal(.failed(.unreachable, at: 0))
        player.wait(1)
        #expect(player.answer(.reachable).loads.count == 1)
        #expect(player.current == "station")
    }

    @Test func aStationWithoutDataIsLoadedAgainThreeTimes() {
        let player = playing([station()] + songs("b"), for: 500)
        player.signal(.stalled(at: 500))
        for _ in 1...3 {
            player.wait(16)
            #expect(player.answer(.reachable).loads.count == 1)
        }
        player.wait(16)
        player.answer(.reachable)
        #expect(player.current == "b")
    }

    /// Their server is not the user's, so a 401 is no end of the session.
    @Test(arguments: [EngineFailure.unauthorized, .forbidden, .missing, .busy, .undecodable])
    func aStationThatFailsIsSkipped(failure: EngineFailure) {
        let player = playing([station()] + songs("b"))
        player.signal(.failed(failure, at: 73))
        #expect(player.current == "b")
        #expect(player.phase == .loading)
    }

    // MARK: Skipping

    @Test func playbackPausesAfterThreeFailuresInARow() {
        let list = songs("a", "b", "c", "d")
        let player = Player()
        player.send(.playList(list, startingAt: 0, shuffled: nil))
        var seen: [String?] = []
        while player.state.isPlaying, seen.count < 10 {
            seen.append(player.current)
            player.signal(.failed(.unreachable, at: 0))
            player.answer(.reachable)
        }
        #expect(seen == ["a", "a", "b", "b", "c", "c"], "One more try each")
        #expect(player.current == "c")
        #expect(player.failure == .paused(list[2]))

        // Playing again starts with a clean record.
        #expect(player.send(.play).loads.map(\.source) == [.original("c")])
        #expect(player.failure == nil)
        player.signal(.failed(.missing, at: 0))
        player.answer(.reachable)
        #expect(player.current == "d")
    }

    @Test func soundEndsTheRowOfFailures() {
        let player = Player { $0.repeatMode = .all }
        player.start(songs("a", "b"))
        for _ in 1...10 {
            for _ in 1...2 {
                player.signal(.failed(.missing, at: 0))
                player.answer(.reachable)
            }
            #expect(player.phase == .loading)
            player.signal(.playing(at: 0))
        }
    }

    @Test(arguments: [RepeatMode.off, .all])
    func withoutAnotherEntryAFailurePauses(mode: RepeatMode) {
        let player = Player { $0.repeatMode = mode }
        player.start(songs("a"))
        player.wait(10)
        player.signal(.failed(.missing, at: 10))
        player.answer(.reachable)
        #expect(player.phase == .paused)
        #expect(player.failure == .paused(player.state.queue.entries[0]))
    }

    @Test func aFailureMovesOnAlsoWithRepeatOne() {
        let player = Player { $0.repeatMode = .one }
        player.start(songs("a", "b"))
        player.signal(.failed(.forbidden, at: 0))
        player.answer(.reachable)
        #expect(player.current == "b")
    }

    @Test func anEntryThatEndsWithoutSoundCountsAsAFailure() {
        let player = Player { $0.repeatMode = .one }
        player.send(.playList(songs("a"), startingAt: 0, shuffled: nil))
        player.signal(.ended(at: 0))
        player.signal(.ended(at: 0))
        #expect(player.phase == .paused)
        #expect(player.effects.loads.count == 2)
    }

    // MARK: What wins over an answer

    enum Command: CaseIterable { case pause, next, timer, outputLost, clear }

    @Test(arguments: Command.allCases, [true, false])
    func whateverTheListenerDoesWinsOverALateAnswer(command: Command, isReconnecting: Bool) {
        let player = playing()
        player.send(.setSleep(.at(player.now.date + 120)))
        player.signal(.failed(.unreachable, at: 73))
        if isReconnecting {
            player.answer(.unreachable)
            player.wait(1)
        }
        let question = player.effects.questions.last ?? 0
        let effects = switch command {
        case .pause: player.send(.pause)
        case .next: player.send(.next)
        case .timer: player.wait(120)
        case .outputLost: player.send(.system(.outputLost))
        case .clear: player.send(.clearQueue)
        }
        #expect(effects.contains(.cancel(.server)))
        let state = (player.current, player.position, player.phase)
        #expect(player.send(.serverState(.reachable, question: question)) == [])
        #expect((player.current, player.position, player.phase) == state)
        #expect(player.current == [.next: "b", .clear: nil][command, default: "a"])
        // The next entry stays silent. While the server is away it is not even loaded, and its question went out.
        let isAsking = command == .next && !isReconnecting
        #expect(player.wait(600).questions == (isAsking ? player.effects.questions.suffix(1) : []))
    }

    @Test func playingAgainAfterAPauseLoadsWhereItWas() {
        let player = playing()
        player.signal(.failed(.unreachable, at: 73))
        player.answer(.unreachable)
        player.send(.pause)
        #expect(player.phase == .paused)
        #expect(player.send(.play).questions.count == 1)
        let load = player.answer(.reachable).loads.first
        #expect(load?.start == 73)
        #expect(load?.source == .original("a"))
    }

    @Test func aFailureWhilePausedIsNotActedOn() {
        let player = playing()
        player.send(.pause)
        let effects = player.signal(.failed(.unreachable, at: 73))
        #expect(effects.questions == [])
        #expect(effects.loads == [])
        #expect(player.failure == nil)
        #expect(player.current == "a")
        #expect(player.send(.play).loads.first?.start == 73)
    }

    @Test func signalsOfAnEarlierLoadAreIgnored() throws {
        let player = playing()
        let old = try #require(player.ticket)
        player.send(.next)
        for signal in [
            EngineSignal.playing(at: 5), .stalled(at: 5), .received, .paused(at: 5), .ended(at: 5),
            .failed(.unreachable, at: 5), .failed(.unauthorized, at: 5),
        ] {
            #expect(player.send(.signal(old, signal)) == [])
        }
        #expect(player.current == "b")
        #expect(player.phase == .loading)
        #expect(player.position == 0)
    }
}
