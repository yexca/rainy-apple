import Foundation
import RainyModel
import Testing
@testable import RainyPlayer

/// Playing while the server is away, with and without downloads.
@MainActor
struct OfflineTests {
    @MainActor
    private final class Downloads {
        var files: [Track.ID: URL] = [:]

        func add(_ ids: String...) {
            for id in ids { files[EntityID(id)] = OfflineTests.file(id) }
        }
    }

    private let downloads = Downloads()

    private nonisolated static func file(_ id: String) -> URL { URL(filePath: "/\(id).mp3") }
    private func file(_ id: String) -> PlaybackSource { .file(Self.file(id)) }

    /// The songs of `ids` are downloaded.
    private func player(_ ids: String..., change: (inout PlayerSettings) -> Void = { _ in }) -> Player {
        for id in ids { downloads.add(id) }
        let player = Player(localFile: { [downloads] in downloads.files[$0] })
        player.change(change)
        return player
    }

    // MARK: Whether there is a connection

    @Test func withoutANetworkItIsOfflineUntilTheServerAnswers() {
        let player = player()
        #expect(player.send(.networkChanged(isAvailable: false)).questions.count == 1)
        #expect(player.state.isServerAway)
        player.answer(.unreachable)
        #expect(player.send(.networkChanged(isAvailable: true)).questions.count == 1)
        #expect(player.state.isServerAway, "A network alone is no answer")
        player.answer(.reachable)
        #expect(!player.state.isServerAway)
    }

    /// Away from home there is a network, but not the server's.
    @Test(arguments: [PlayerEvent.connectionMayBeBack, .networkChanged(isAvailable: true)])
    func aServerThatDoesNotAnswerIsAway(event: PlayerEvent) {
        let player = player("a")
        player.start(songs("a"))
        #expect(player.send(event).questions.count == 1)
        #expect(!player.state.isServerAway)
        #expect(player.answer(.unreachable) == [], "What plays from its file goes on")
        #expect(player.state.isServerAway)
        #expect(player.phase == .playing)
    }

    /// The server may run on this Mac.
    @Test func aServerThatAnswersWithoutANetworkIsThere() {
        let player = player()
        player.start(songs("a", "b"))
        player.send(.networkChanged(isAvailable: false))
        player.answer(.reachable)
        #expect(player.send(.next).loads.map(\.source) == [.original("b")])
    }

    @Test func aQuestionFromBeforeTheNetworkChangedSaysNothing() {
        let player = player()
        player.send(.connectionMayBeBack)
        let old = player.effects.questions[0]
        let effects = player.send(.networkChanged(isAvailable: false))
        #expect(effects == [.cancel(.server), .checkServer(question: old + 1)])
        player.send(.serverState(.reachable, question: old))
        #expect(player.state.isServerAway)
    }

    @Test func everyNewEntryAsksOnceAndDoesNotWaitForTheAnswer() {
        let player = player("a", "b", "c")
        player.start(songs("a", "b", "c"))
        #expect(player.send(.next).questions == [], "Not while the server is there")
        player.send(.previous)
        player.signal(.playing(at: 0))
        player.goOffline()

        let effects = player.send(.next)
        #expect(effects.loads.map(\.source) == [file("b")])
        #expect(effects.questions.count == 1)
        player.answer(.unreachable)
        player.signal(.playing(at: 0))
        #expect(player.wait(170).questions == [], "Only when an entry begins")
        player.send(.next)
        player.answer(.reachable)
        #expect(!player.state.isServerAway)
    }

    @Test(arguments: [RepeatMode.off, .one])
    func anEntryThatWasPreloadedAsksToo(mode: RepeatMode) {
        let player = player("a", "b") {
            $0.preloadsNext = true
            $0.repeatMode = mode
        }
        player.start(songs("a", "b"))
        player.goOffline()
        #expect(player.wait(179.9).preloads.map(\.source) == [file(mode == .one ? "a" : "b")])
        let effects = player.signal(.ended(at: 180))
        #expect(effects.loads == [])
        #expect(effects.questions.count == 1)
    }

    @Test func aSessionThatIsOverIsNoticedToo() {
        let player = player("a")
        player.start(songs("a"))
        player.send(.connectionMayBeBack)
        player.answer(.signedOut)
        #expect(player.failure == .signedOut)
        #expect(player.phase == .paused)
        #expect(!player.state.isServerAway)
    }

    // MARK: The current entry

    @Test func aSongThatWasNotHeardGivesWayToTheFirstDownload() {
        let player = player("c")
        let list = songs("a", "b", "c")
        player.send(.playList(list, startingAt: 0, shuffled: nil))
        player.send(.networkChanged(isAvailable: false))
        #expect(player.current == "a", "The question is on its way")
        #expect(player.answer(.unreachable).loads.map(\.source) == [file("c")])
        #expect(player.failure == .needsConnection(list[0]))
        #expect(player.queue == ["a", "b", "c"])
        #expect(player.phase == .loading)
    }

    @Test func aSongThatBreaksBeforeItIsHeardGivesWayWithTheFirstAnswerThatDoesNotCome() {
        let player = player("b")
        player.send(.playList(songs("a", "b"), startingAt: 0, shuffled: nil))
        player.signal(.failed(.unreachable, at: 0))
        #expect(player.current == "a")
        #expect(player.answer(.unreachable).loads.map(\.source) == [file("b")])
    }

    @Test func aSongThatWasHeardIsTriedForTenSecondsBeforeItGivesWay() {
        let player = player("b")
        let list = songs("a", "b")
        player.start(list)
        player.wait(73)
        player.signal(.failed(.unreachable, at: 73))
        let end = player.now.uptime + 10
        while player.now.uptime < end - 0.6 {
            player.answer(.unreachable)
            #expect(player.current == "a")
            #expect(player.phase == .reconnecting)
            player.wait(0.5)
        }
        #expect(player.effects.questions.count >= 3)
        #expect(player.wait(end - player.now.uptime - 0.01).loads == [])
        #expect(player.failure == nil)
        #expect(player.wait(0.02).loads.map(\.source) == [file("b")])
        #expect(player.failure == .needsConnection(list[0]))
    }

    /// Its answer takes up to 8 seconds, so there may be only one by then.
    @Test func aServerThatHasNotSaidAnythingYetIsWaitedFor() {
        let player = player("b")
        player.start(songs("a", "b"))
        player.signal(.failed(.unreachable, at: 0))
        player.wait(12)
        #expect(player.current == "a")
        player.answer(.unreachable)
        #expect(player.current == "b")
    }

    @Test(arguments: [0.5, 9.5])
    func aShortBreakCostsNoSong(seconds: TimeInterval) {
        let player = player("b")
        player.start(songs("a", "b"))
        player.wait(73)
        player.send(.networkChanged(isAvailable: false))
        player.answer(.unreachable)
        player.signal(.failed(.unreachable, at: 73))
        player.answer(.unreachable)
        player.wait(seconds)
        player.send(.networkChanged(isAvailable: true))
        let load = player.answer(.reachable).loads.first
        #expect(load?.source == .original("a"))
        #expect(load?.start == 73)
        #expect(player.failure == nil)
        player.signal(.playing(at: 73))
        #expect(player.wait(60).loads == [])
    }

    @Test func whatIsBufferedPlaysOn() {
        let player = player("b")
        player.start(songs("a", "b"))
        player.goOffline()
        #expect(player.wait(60).loads == [])
        #expect(player.phase == .playing)
        player.signal(.stalled(at: 60))
        #expect(player.wait(3.1).questions.count == 1)
        player.answer(.unreachable)
        player.wait(9)
        #expect(player.current == "a")
        player.wait(1)
        #expect(player.current == "b")
    }

    @Test func aSongThatWasDownloadedWhileItPlayedGoesOnFromItsFile() {
        let player = player()
        player.start(songs("a", "b"))
        player.wait(73)
        downloads.add("a")
        let effects = player.signal(.failed(.unreachable, at: 73))
        #expect(effects.loads.map(\.source) == [file("a")])
        #expect(effects.loads.first?.start == 73)
        #expect(effects.questions == [])
    }

    // MARK: What comes next

    @Test func nextPreviousAndTheEndOfAnEntryPassOverWhatIsNotDownloaded() {
        let player = player("b", "e", "h")
        let list = songs("a", "b", "c", "d", "e", "f", "g", "h")
        player.start(list, at: 1)
        player.goOffline()
        #expect(player.send(.next).loads.map(\.source) == [file("e")])
        #expect(player.failure == .needsConnection(list[2]), "The one whose turn it was")
        player.signal(.playing(at: 0))
        #expect(player.send(.previous).loads.map(\.source) == [file("b")])
        player.send(.next)
        player.signal(.playing(at: 0))
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [file("h")])
        #expect(player.queue == list.names)
    }

    @Test func theFirstDownloadStartsOverWhenThereIsNoneBeforeIt() {
        let player = player("b")
        player.start(songs("a", "b"), at: 1)
        player.goOffline()
        #expect(player.send(.previous).contains(.seek(to: 0)))
        #expect(player.current == "b")
        #expect(player.failure == nil)
    }

    @Test func repeatAllGoesRoundTheDownloads() {
        let player = player("b", "d") { $0.repeatMode = .all }
        player.start(songs("a", "b", "c", "d", "e"), at: 3)
        player.goOffline()
        player.send(.next)
        #expect(player.current == "b")
        player.send(.previous)
        #expect(player.current == "d")

        downloads.files["b"] = nil
        player.signal(.playing(at: 0))
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [file("d")], "It is alone")
    }

    @Test func repeatOneRepeatsADownloadAndLeavesAnythingElse() {
        let player = player("b", "c") { $0.repeatMode = .one }
        player.start(songs("a", "b", "c"))
        player.goOffline()
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [file("b")])
        player.signal(.playing(at: 0))
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [file("b")])
    }

    @Test func shuffledEntriesPassInTheirNewOrder() throws {
        let player = player("a", "c", "e", "g") { $0.repeatMode = .all }
        player.start(songs("a", "b", "c", "d", "e", "f", "g", "h"))
        player.send(.setShuffled(true))
        player.goOffline()
        let expected = player.queue.filter { downloads.files[EntityID($0)] != nil }
        var heard = [try #require(player.current)]
        for _ in 1...3 {
            player.send(.next)
            heard.append(try #require(player.current))
        }
        #expect(heard == expected)
    }

    @Test func thePreloadIsWhatCanPlay() {
        let player = player("c") { $0.preloadsNext = true }
        player.start(songs("a", "b", "c"))
        #expect(player.wait(165).preloads.map(\.source) == [.original("b")])
        player.send(.networkChanged(isAvailable: false))
        #expect(player.effects.suffix(3).contains(.cancelPreload))
        #expect(player.effects.preloads.last?.source == file("c"))
        player.answer(.unreachable)
        // It comes back in time.
        #expect(player.send(.networkChanged(isAvailable: true)).preloads == [])
        #expect(player.answer(.reachable).preloads.map(\.source) == [.original("b")])
        player.wait(15)
        player.signal(.ended(at: 180))
        #expect(player.current == "b")
        #expect(player.failure == nil)
    }

    @Test func aPreloadFromTheServerStaysWhenNothingElseCanPlay() {
        let player = player { $0.preloadsNext = true }
        player.start(songs("a", "b"))
        player.wait(165)
        #expect(!player.goOffline().contains(.cancelPreload))
        player.wait(15)
        #expect(player.signal(.ended(at: 180)).loads == [])
        player.answer(.unreachable)
        #expect(player.current == "b")
        #expect(player.signal(.playing(at: 0)).loads == [])
        #expect(player.phase == .playing)
    }

    @Test func nothingIsPreloadedFromAServerThatIsAway() {
        let player = player { $0.preloadsNext = true }
        player.start(songs("a", "b"))
        player.goOffline()
        #expect(player.wait(179).preloads == [])
        #expect(player.send(.connectionMayBeBack).preloads == [])
        #expect(player.answer(.reachable).preloads.map(\.source) == [.original("b")])
    }

    @Test func aDownloadThisDeviceCannotPlayDoesNotCount() {
        downloads.add("b", "c")
        let player = Player(canPlay: { $0.suffix != "ape" }, localFile: { [downloads] in downloads.files[$0] })
        player.start(songs("a") + [QueueEntry(track("b") { $0.suffix = "ape" })] + songs("c"))
        player.goOffline()
        player.send(.next)
        #expect(player.current == "c")
    }

    @Test func aSongInsideAFileIsThereWhenTheFileIs() {
        let player = player("file")
        player.start(songs("a") + [song(inside: track("other", duration: 3600)), song()])
        player.goOffline()
        let load = player.send(.next).loads.first
        #expect(load?.source == file("file"))
        #expect(load?.start == 600)
    }

    @Test func suggestionsArePassedOverToo() {
        let player = player("y") { $0.isInfinite = true }
        player.start(songs("a"))
        player.send(.songs([track("x"), track("y"), track("z")], request: player.effects.searches[0].number))
        player.goOffline()
        #expect(player.send(.next).loads.map(\.source) == [file("y")])
    }

    @Test func moreSongsAreAskedForWhenTheServerIsBack() {
        let player = player("a", "b") { $0.isInfinite = true }
        player.goOffline()
        player.start(songs("a", "b"))
        player.answer(.unreachable)
        #expect(player.wait(100).searches == [])
        #expect(player.effects.searches == [])
        player.send(.connectionMayBeBack)
        #expect(player.answer(.reachable).searches.count == 1)
    }

    // MARK: What the listener hears of it

    @Test func theListenerHearsOfItOnceUntilTheServerAnswers() throws {
        let player = player("a", "d", "f", "h")
        player.start(songs("a", "b", "c", "d", "e", "f", "g", "h"))
        player.goOffline()
        player.send(.next)
        let notice = try #require(player.state.notices.failure)
        player.answer(.unreachable)
        player.send(.next)
        #expect(player.current == "f")
        #expect(player.state.notices.failure == notice)

        player.send(.dismiss(.failure))
        player.signal(.playing(at: 0))
        player.send(.next)
        #expect(player.current == "h")
        player.send(.pause)
        player.send(.play)
        player.send(.jump(to: player.state.queue.entries[1].id))
        #expect(player.current == "d")
        // The network alone is no answer.
        player.send(.networkChanged(isAvailable: true))
        player.answer(.unreachable)
        player.send(.next)
        #expect(player.current == "f")
        #expect(player.failure == nil)

        player.send(.connectionMayBeBack)
        player.answer(.reachable)
        player.signal(.playing(at: 0))
        player.goOffline()
        player.send(.next)
        #expect(player.current == "h")
        #expect(player.failure == .needsConnection(player.state.queue.entries[6]), "Another outage")
    }

    @Test func skipsAreNoFailures() {
        let player = player("a", "h")
        let list = songs("a", "b", "c", "d", "e", "f", "g", "h", "i")
        player.start(list)
        player.goOffline()
        for index in 1...6 {
            player.send(.jump(to: list[index].id))
            #expect(player.current == "h")
            #expect(player.phase == .loading)
        }
        // The first two of three.
        player.answer(.reachable)
        for _ in 1...2 {
            player.send(.jump(to: list[1].id))
            player.signal(.failed(.missing, at: 0))
            player.answer(.reachable)
            #expect(player.state.isPlaying)
        }
    }

    // MARK: Nothing can play

    @Test(arguments: [true, false])
    func aSongTheListenerChoseWaitsWhenNothingAfterItCanPlay(isFromQueue: Bool) {
        let player = player("a")
        let list = songs("a", "b", "c")
        player.start(list)
        player.goOffline()
        let effects = isFromQueue
            ? player.send(.jump(to: list[1].id)) : player.send(.playList(list, startingAt: 1, shuffled: nil))
        #expect(effects.loads == [])
        #expect(effects.questions.count == 1)
        #expect(player.current == "b")
        #expect(player.phase == .reconnecting)
        for _ in 1...5 {
            #expect(player.answer(.unreachable).loads == [])
            #expect(player.wait(15).questions.count == 1)
        }
        #expect(player.failure == nil)
        #expect(player.answer(.reachable).loads.map(\.source) == [.original("b")])
    }

    @Test func theNextEntryWaitsForItsTurnWhenNoneCanPlay() {
        let player = player("a")
        player.start(songs("a", "b", "c"))
        player.goOffline()
        player.wait(180)
        #expect(player.signal(.ended(at: 180)).loads == [])
        #expect(player.current == "b")
        #expect(player.phase == .reconnecting)
        #expect(player.failure == nil)
    }

    @Test func aDownloadThatIsQueuedEndsTheWait() {
        let player = player("x")
        player.start(songs("a"))
        player.goOffline()
        let list = songs("b", "c")
        player.send(.playList(list, startingAt: 0, shuffled: nil))
        player.answer(.unreachable)
        #expect(player.send(.addToQueue(songs("x"))).loads.map(\.source) == [file("x")])
        #expect(player.failure == .needsConnection(list[0]))
    }

    @Test func theEndOfTheQueueIsStillItsEnd() {
        let player = player("a", "b")
        player.start(songs("a", "b"), at: 1)
        player.goOffline()
        player.wait(180)
        player.signal(.ended(at: 180))
        #expect(player.phase == .paused)
        #expect(player.current == "b")
        #expect(player.failure == nil)
    }

    // MARK: When it is back

    @Test func everythingIsAsUsualWhenTheServerAnswersAndNothingGoesBack() {
        let player = player("a", "d")
        player.start(songs("a", "b", "c", "d", "e"))
        player.goOffline()
        player.send(.next)
        player.signal(.playing(at: 0))
        player.wait(30)
        #expect(player.answer(.reachable) == [])
        #expect(player.current == "d")
        #expect(player.phase == .playing)
        #expect(player.send(.next).loads.map(\.source) == [.original("e")])
        player.signal(.playing(at: 0))
        player.send(.previous)
        #expect(player.send(.previous).loads.map(\.source) == [.original("c")])
    }

    // MARK: While paused

    @Test func whilePausedNothingHappens() {
        let player = player("b")
        player.start(songs("a", "x", "b"))
        player.wait(30)
        player.send(.pause)
        let effects = player.goOffline() + player.wait(600)
        #expect(effects.filter { if case .checkServer = $0 { false } else { true } } == [])
        #expect(effects.questions.count == 1)
        #expect(player.current == "a")
        #expect(player.position == 30)
        #expect(player.failure == nil)
        player.send(.next)
        #expect(player.current == "b", "It is still the listener who moves")
        #expect(player.effects.loads.count == 1)
        #expect(player.failure == nil)
    }

    /// The last answer may be from long ago.
    @Test func playingAgainAsksBeforeTheEntryGivesWay() {
        let list = songs("a", "b")
        func restored() -> Player {
            let player = player("b")
            player.send(.deviceQueue(ArchivedQueue(
                entries: list, originalOrder: nil,
                place: ArchivedPlace(entry: list[0].id, position: 60, serverMarks: [])
            )))
            player.goOffline()
            let effects = player.send(.play)
            #expect(effects.loads == [])
            #expect(effects.questions.count == 1)
            return player
        }
        let back = restored()
        #expect(back.answer(.reachable).loads.first?.start == 60)
        #expect(back.current == "a")
        let away = restored()
        #expect(away.answer(.unreachable).loads.map(\.source) == [file("b")])
        #expect(away.failure == .needsConnection(list[0]))
    }

    // MARK: A download that is no good

    @Test(arguments: [EngineFailure.undecodable, .missing, .forbidden])
    func theServersFileTakesThePlaceOfABrokenDownload(failure: EngineFailure) {
        let player = player("a")
        player.start(songs("a", "b"))
        player.wait(73)
        let effects = player.signal(.failed(failure, at: 73))
        #expect(effects.contains(.reportBrokenFile(Self.file("a"), of: "a")))
        #expect(effects.loads.map(\.source) == [.original("a")])
        #expect(effects.loads.first?.start == 73)
        #expect(effects.questions == [])
        #expect(player.failure == nil)

        player.signal(.playing(at: 73))
        player.send(.next)
        #expect(player.send(.previous).loads.map(\.source) == [.original("a")])
        #expect(player.reports.count == 1)

        downloads.files["a"] = URL(filePath: "/another.mp3")
        player.send(.next)
        #expect(player.send(.previous).loads.map(\.source) == [.file(URL(filePath: "/another.mp3"))])
    }

    /// The system may be the reason, so it gets the tries that a stream gets.
    @Test func aDownloadThatStopsOrStaysSilentIsLoadedAgainFirst() {
        let stopping = player("a", "b")
        stopping.start(songs("a"))
        #expect(stopping.signal(.failed(.unreachable, at: 0)).loads.map(\.source) == [file("a")])
        #expect(stopping.signal(.failed(.unreachable, at: 0)).loads.map(\.source) == [.original("a")])
        #expect(stopping.reports == [Self.file("a")])

        let silent = player("a", "b")
        silent.send(.playList(songs("b"), startingAt: 0, shuffled: nil))
        #expect(silent.wait(45.1).loads.map(\.source) == [file("b"), file("b"), file("b")])
        #expect(silent.wait(15).loads.map(\.source) == [.original("b")])
        #expect(silent.reports == [Self.file("b")])
        #expect(silent.effects.questions == [])
    }

    @Test func aBrokenDownloadIsNoneWhileTheServerIsAway() {
        let player = player("a", "b", "d")
        let list = songs("a", "b", "c", "d")
        player.start(list)
        player.goOffline()
        player.send(.next)
        player.signal(.failed(.undecodable, at: 0))
        #expect(player.current == "d")
        #expect(player.failure == .needsConnection(list[1]))
        #expect(player.reports == [Self.file("b")])
    }

    @Test func aBrokenPreloadIsReportedAndTheEntryLoadsFromTheServerInItsTurn() {
        let player = player("b") { $0.preloadsNext = true }
        player.start(songs("a", "b"))
        let ticket = player.wait(165).preloads[0].ticket
        let effects = player.send(.signal(ticket, .failed(.undecodable, at: 0)))
        #expect(effects == [.reportBrokenFile(Self.file("b"), of: "b")])
        player.wait(15)
        #expect(player.signal(.ended(at: 180)).loads.map(\.source) == [.original("b")])
    }

    @Test func aPreloadStaysWhenItsDownloadIsComplete() {
        let player = player { $0.preloadsNext = true }
        player.start(songs("a", "b", "c"))
        let ticket = player.wait(165).preloads.first?.ticket
        downloads.add("b")
        let effects = player.wait(15) + player.goOffline()
        #expect(!effects.contains(.cancelPreload))
        #expect(effects.preloads == [])
        #expect(player.signal(.ended(at: 180)).loads == [])
        #expect(player.ticket == ticket)
        #expect(player.current == "b")
    }

    // MARK: Episodes

    @Test func anEpisodeStartsWhereThisDeviceKnowsWhenTheServerCannotTell() {
        let player = player("e", "b")
        player.start([QueueEntry(episode("e"))] + songs("b"), of: .success(600))
        player.wait(100)
        player.goOffline()
        player.send(.next)
        #expect(player.send(.previous).contains(.readBookmark("e")))
        #expect(player.send(.bookmark(.failure(.failed), of: "e")).loads.first?.start == 700)

        player.send(.next)
        player.send(.previous)
        #expect(player.wait(4).loads.first?.start == 700, "It does not wait for long")
    }

    @Test func anEpisodeThatWasFinishedStartsOver() {
        let player = player("e", "b")
        player.start([QueueEntry(episode("e"))] + songs("b"), of: .success(3500))
        player.goOffline()
        player.wait(100)
        player.signal(.ended(at: 3600))
        player.send(.previous)
        #expect(player.send(.bookmark(.failure(.failed), of: "e")).loads.first?.start == 0)
    }

    // MARK: Radio

    @Test func aStationNeedsANetworkButNotTheServer() {
        let player = player("c")
        let list = songs("a") + [station()] + songs("c")
        player.start(list)
        player.send(.connectionMayBeBack)
        player.answer(.unreachable)
        player.send(.next)
        #expect(player.current == "station")
        player.answer(.unreachable)
        #expect(player.current == "station", "It is not waiting for the server")
        player.signal(.playing(at: 0))

        player.send(.previous)
        player.send(.networkChanged(isAvailable: false))
        player.answer(.unreachable)
        player.send(.playList(list, startingAt: 1, shuffled: nil))
        #expect(player.current == "c")
        #expect(player.failure == .needsConnection(list[1]))
    }

    @Test func theServerComesAndGoesWithoutAStationNoticing() {
        let player = player("b")
        player.start([station()] + songs("b"))
        for state in [ServerState.unreachable, .reachable, .unreachable] {
            player.send(.connectionMayBeBack)
            #expect(player.answer(state) == [])
            player.wait(100)
        }
        #expect(player.phase == .playing)
    }

    /// The listener left home: the server stays away, and the station changed networks.
    @Test func aStationThatBreaksWhileTheServerIsAwayIsTriedAgainItself() throws {
        let player = player()
        player.start([station()] + songs("b"))
        player.wait(500)
        player.signal(.failed(.unreachable, at: 500))
        #expect(player.answer(.unreachable).loads.count == 1)
        for longest in [1.0, 2, 4, 8, 15, 15] {
            let effects = player.signal(.failed(.unreachable, at: 0))
            #expect(effects.loads == [])
            #expect(player.phase == .reconnecting)
            let delay = try #require(player.state.secondsUntilNextStep)
            #expect((longest / 2...longest).contains(delay))
            #expect(player.wait(delay + 0.001).questions.count == 1)
            #expect(player.answer(.unreachable).loads.count == 1)
        }
        player.signal(.playing(at: 0))
        #expect(player.current == "station")
        #expect(player.wait(600).questions == [])
    }

    @Test func aServerThatIsKnownToBeAwayIsNotAskedAboutAStationFirst() {
        let player = player()
        player.start([station()])
        player.send(.connectionMayBeBack)
        player.answer(.unreachable)
        let effects = player.signal(.failed(.unreachable, at: 0))
        #expect(effects.loads.count == 1)
        #expect(effects.questions == [])
        #expect(player.signal(.failed(.unreachable, at: 0)).questions.count == 1)
    }

    @Test func aStationThatKeepsBreakingIsNotLoadedWithoutEnd() {
        let player = player()
        player.start([station()])
        player.send(.connectionMayBeBack)
        player.answer(.unreachable)
        var loads = 0
        for _ in 1...20 where player.ticket != nil {
            player.signal(.playing(at: 0))
            let effects = player.signal(.failed(.unreachable, at: 0))
            loads += effects.loads.count + (effects.questions.isEmpty ? 0 : player.answer(.unreachable).loads.count)
        }
        #expect(loads == 3)
        #expect(player.wait(1).questions.count == 1)
        #expect(player.answer(.unreachable).loads.count == 1)
    }

    /// A station that connects again is not given up, one that fails is after ten seconds.
    @Test(arguments: [true, false])
    func aStationThatStaysAwayGivesWayToADownload(isSilent: Bool) {
        let player = player("c")
        let list = [station(), station("other")] + songs("b", "c")
        player.start(list)
        player.wait(500)
        player.signal(.failed(.unreachable, at: 500))
        player.answer(.unreachable)
        if !isSilent { player.signal(.failed(.unreachable, at: 0)) }
        let patience = isSilent ? 15.0 : 10
        player.wait(patience - 0.1)
        #expect(player.current == "station")
        #expect(player.wait(0.2).loads.map(\.source) == [file("c")])
        #expect(player.failure == .needsConnection(list[0]))
    }

    @Test func aStationGoesOnWithTheNetworkAndNotWithTheServer() {
        let player = player()
        player.start([station()])
        player.send(.networkChanged(isAvailable: false))
        player.answer(.unreachable)
        player.signal(.failed(.unreachable, at: 10))
        #expect(player.answer(.unreachable).loads == [])
        #expect(player.wait(60).loads == [])
        let effects = player.send(.networkChanged(isAvailable: true))
        #expect(effects.loads.count == 1)
        player.signal(.playing(at: 0))
        #expect(player.answer(.unreachable) == [])
        #expect(player.phase == .playing)
    }
}

extension Player {
    /// The network goes away, and the server with it.
    @discardableResult
    fileprivate func goOffline() -> [PlayerEffect] {
        send(.networkChanged(isAvailable: false)) + answer(.unreachable)
    }

    /// Plays a list that begins with an episode, up to its first sound.
    fileprivate func start(_ entries: [QueueEntry], of bookmark: Result<TimeInterval?, ServiceError>) {
        send(.playList(entries, startingAt: 0, shuffled: nil))
        if let track = entries[0].track { send(.bookmark(bookmark, of: track.id)) }
        signal(.playing(at: effects.loads.last?.start ?? 0))
    }

    /// The downloads that were reported as broken.
    fileprivate var reports: [URL] {
        effects.compactMap { if case .reportBrokenFile(let file, _) = $0 { file } else { nil } }
    }
}
