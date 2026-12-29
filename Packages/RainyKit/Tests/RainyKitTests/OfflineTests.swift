import Foundation
import RainyAPI
import RainyAudio
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyStore

/// Downloads as a part of a session: what the player does with them, and what becomes of them when the session ends.
@Suite(.ownDirectory)
@MainActor
struct OfflineTests {
    private let rainy: FakeRainy
    private let credentials = MemoryCredentials()
    private let id = UUID()
    private let episode: Track

    init() async throws {
        rainy = try await FakeRainy()
        var show = FakeRainy.album("show", ["e1"])
        (show.tracks[0].duration, show.tracks[0].program) = (600, true)
        episode = show.tracks[0]
        rainy.change { [show] in $0.albums = [FakeRainy.album("a1", ["s1", "s2", "s3"]), show] }
    }

    private func session(
        token: String = "test-first", engine: any AudioEngine = StubEngine(),
        settings: PlayerSettings = PlayerSettings(), time: ManualTime? = nil
    ) throws -> AccountSession {
        let credential = try rainy.credential(id: id, token: token)
        try credentials.save(credential)
        return AccountSession(
            APIClient(credential), in: credentials, settings: settings, directory: TestDirectory.url,
            archive: TestDirectory.archive(in: TestDirectory.url), openStore: TestDirectory.openStore,
            engine: engine, controls: StubControls(), freeByteCount: { _ in nil }, now: { time?.now ?? .now },
            sleep: { if let time { try await time.sleep($0) } else { try await Task.sleep(for: $0) } }
        )
    }

    /// Leaves an album and an episode on the device.
    private func downloadEverything() async throws {
        let session = try session()
        try await until { session.downloads.canDownload }
        session.downloads.download(Album(id: "a1"))
        session.downloads.download(episode)
        try await until("the downloads") { session.downloads.isDone }
        await session.close()
    }

    // MARK: Playing

    /// The app starts on a plane.
    @Test func whatIsHerePlaysWithoutTheServer() async throws {
        try await downloadEverything()
        rainy.server.isOffline = true
        let engine = StubEngine()
        var settings = PlayerSettings()
        settings.preloadsNext = false
        let session = try session(engine: engine, settings: settings)
        await session.restoring.value
        let count = rainy.requests.count
        session.player.play(FakeRainy.album("a1", ["s1", "s2"]).tracks)
        let file = try #require(session.downloads.file(of: "s1"))
        #expect(engine.loads.map(\.source) == [.file(file)], "At once, before anybody noticed that the server is away")
        engine.report(.playing(at: 0))
        try await until { session.player.isOffline }
        engine.report(.ended(at: 2))
        #expect(session.player.current?.title == "Song s2")
        #expect(engine.loads.last?.source == session.downloads.file(of: "s2").map { .file($0) })
        #expect(rainy.requests.count == count)
        #expect(session.player.notices.failure == nil)
        await session.close()
    }

    /// The real engine, muted, plays the files from their beginning to their end.
    @Test func theFilesPlayFromBeginningToEnd() async throws {
        try await downloadEverything()
        rainy.server.isOffline = true
        let session = try session(engine: QueuePlayerEngine.muted(APIClient(rainy.credential())))
        await session.restoring.value
        let count = rainy.requests.count
        session.player.play(FakeRainy.album("a1", ["s1", "s2"]).tracks)
        try await until("the first song") { session.player.phase == .playing }
        try await until("the second song") { session.player.currentIndex == 1 && session.player.phase == .playing }
        try await until("the end") { session.player.phase == .paused }
        #expect(session.player.notices.failure == nil)
        try await until("both plays") { session.unsentCount == 2 }
        #expect(rainy.requests.count == count)
        await session.close()
        rainy.server.isOffline = false
        let next = try self.session()
        try await until { rainy.now.plays.map(\.trackId) == ["s1", "s2"] }
        await next.close()
    }

    @Test func aFileThatDoesNotPlayIsLoadedAgain() async throws {
        try await downloadEverything()
        let engine = StubEngine()
        let session = try session(engine: engine)
        try await until { session.downloads.canDownload && session.downloads.isIdle }
        let file = try #require(session.downloads.file(of: "s1"))
        try Data("noise".utf8).write(to: file)
        session.player.play(FakeRainy.album("a1", ["s1"]).tracks)
        engine.report(.failed(.undecodable, at: 0))
        #expect(engine.loads.last?.source == .original("s1"), "The server helps out")
        try await until { session.downloads.song("s1")?.state == .finished }
        #expect(session.downloads.file(of: "s1") != file)
        await session.close()
    }

    // MARK: Episodes

    @Test func anEpisodeGoesOnWhereItWasWithoutTheServer() async throws {
        try await downloadEverything()
        let loud = StubEngine()
        let first = try session(engine: loud)
        await first.restoring.value
        first.player.play([episode])
        try await until { loud.isLoaded }
        loud.report(.playing(at: 0))
        first.player.seek(to: 300)
        try await until { rainy.now.bookmarks == ["e1": 300_000] && first.unsentCount == 0 }
        await first.close()

        // Another device is further by now, which this one cannot know.
        rainy.change { $0.bookmarks = ["e1": 420_000] }
        rainy.server.isOffline = true
        let engine = StubEngine()
        let second = try session(engine: engine)
        await second.restoring.value
        try await until { second.player.isOffline }
        second.player.clearQueue()
        second.player.play([episode])
        try await until { engine.isLoaded }
        #expect(engine.loads.last?.start == 300)
        await second.close()
        #expect(rainy.now.bookmarks == ["e1": 420_000])
    }

    /// It was heard elsewhere, and this device only downloaded it.
    @Test func aDownloadedEpisodeKnowsWhereTheServerWas() async throws {
        rainy.change { $0.bookmarks = ["e1": 420_000] }
        try await downloadEverything()
        rainy.server.isOffline = true
        let engine = StubEngine()
        let second = try session(engine: engine)
        await second.restoring.value
        second.player.play([episode])
        try await until { engine.isLoaded }
        #expect(engine.loads.last?.start == 420)
        await second.close()
    }

    /// As long as the server is there, it knows better.
    @Test func theServersPositionIsReadAndRemembered() async throws {
        rainy.change { $0.bookmarks = ["e1": 100_000] }
        try await downloadEverything()
        rainy.change { $0.bookmarks = ["e1": 200_000] }
        let engine = StubEngine()
        let first = try session(engine: engine)
        await first.restoring.value
        try await until { !first.player.isOffline && rainy.count("GET /api/me") > 1 }
        first.player.play([episode])
        try await until { engine.isLoaded }
        #expect(engine.loads.last?.start == 200)
        #expect(await first.outbox.lastPosition(in: "e1") == 200)
        // A screen that shows the progress reads it, too.
        rainy.change { $0.bookmarks = ["e1": 250_000] }
        _ = try await first.send(.bookmarks(of: ["e1"]))
        #expect(await first.outbox.lastPosition(in: "e1") == 250)
        await first.close()
    }

    // MARK: What is asked on the device first

    @Test func answersThatAreHereAreNotAskedFor() async throws {
        let segments = [TrackSegment(position: 1, startMs: 0, endMs: 1000, title: "First")]
        rainy.change {
            ($0.albums[0].tracks[0].segmentCount, $0.albums[0].tracks[0].coverArt) = (1, "c1")
            $0.music.segments = ["s1": segments]
            $0.music.pictures = ["c1": Data("picture".utf8)]
            $0.music.loudness = ["s1": Loudness(gain: -5, peak: 0.5), "t1": Loudness(gain: -6, peak: 0.6)]
        }
        var settings = PlayerSettings()
        settings.replayGain = .track
        let session = try session(settings: settings)
        try await until { session.downloads.canDownload }
        session.downloads.download(Album(id: "a1"))
        try await until("the downloads") { session.downloads.isDone }
        // The last answers may still be on their way to the database.
        #expect(await session.downloads.write { _ in }.value)
        rainy.server.isOffline = true
        let services = AccountServices(
            client: session.client, outbox: session.outbox, downloads: session.downloads,
            connection: Connection(outbox: session.outbox, downloads: session.downloads)
        )
        #expect(try await services.segments(of: "s1") == segments)
        #expect(try await services.loudness(of: "s1") == Loudness(gain: -5, peak: 0.5))
        await #expect(throws: ServiceError.self) { try await services.loudness(of: "t1") }
        await session.close()

        let store = await AccountStore.open(in: TestDirectory.url)
        let covers = CoverSource(client: session.client, store: Task { store })
        #expect(try await covers.picture("c1", size: 256) == Data("picture".utf8))
        await #expect(throws: APIError.self) { try await covers.picture("c2", size: 256) }
        await store.close()
    }

    // MARK: The connection

    @Test func withoutANetworkNobodyIsAsked() async throws {
        let time = ManualTime()
        let session = try session(time: time)
        // The first state of the network is told like any other.
        try await until { rainy.count("GET /api/me") == 1 && !session.player.isOffline }
        try await until { session.downloads.canDownload && session.downloads.isIdle }
        rainy.server.isOffline = true
        await session.outbox.add(.play("t1"))
        session.downloads.download(FakeRainy.tracks[0])
        try await until { session.downloads.pause == .noAnswer && time.sleeperCount == 2 }
        let tries = time.pauses.count
        session.networkChanged(isAvailable: false)
        #expect(session.player.isOffline)
        try await Task.sleep(for: .milliseconds(100))
        #expect(time.pauses.count == tries, "Whoever tries again waits again")

        rainy.server.isOffline = false
        session.networkChanged(isAvailable: true)
        try await until { !session.player.isOffline && session.downloads.song("t1")?.state == .finished }
        try await until { rainy.now.plays.count == 1 }
        await session.close()
    }

    /// Whoever gets an answer first tells the others.
    @Test(arguments: ["screen", "player", "download", "outbox"])
    func anyAnswerEndsTheWait(of somebody: String) async throws {
        let time = ManualTime()
        let session = try session(time: time)
        try await until { rainy.count("GET /api/me") == 1 && !session.player.isOffline }
        try await until { session.downloads.canDownload && session.downloads.isIdle }
        rainy.server.isOffline = true
        await session.outbox.add(.play("t1"))
        session.downloads.download(FakeRainy.tracks[0])
        try await until {
            // The answer to an earlier question may still be on its way, and nobody asks twice at a time.
            if !session.player.isOffline { session.player.checkConnection() }
            return session.player.isOffline && session.downloads.pause == .noAnswer && time.sleeperCount == 2
        }
        rainy.server.isOffline = false
        switch somebody {
        case "screen": _ = try await session.send(.me)
        case "player": session.player.checkConnection()
        case "download": session.downloads.wake()
        default: session.outbox.wake()
        }
        try await until { !session.player.isOffline }
        try await until { rainy.now.plays.count == 1 && session.downloads.song("t1")?.state == .finished }
        await session.close()
    }

    // MARK: The end of a session

    /// Holds back every answer to a download after its first bytes.
    private func holdDownloads() -> AsyncStream<Never>.Continuation {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path.hasPrefix("/api/download/"), request.headers["range"] == nil else { return false }
                let file = FakeRainy.file(of: Track.ID(String(request.path.split(separator: "/").last ?? "")))
                let headers = ["Content-Disposition": "attachment", "ETag": "\"\(file.count)-1\""]
                try await reply.begin(headers: headers, length: file.count)
                try await reply.write(file.prefix(10_000))
                for await _ in gate {}
                return true
            }
        }
        return open
    }

    @Test func signingInAgainGoesOnWithTheNewSession() async throws {
        let open = holdDownloads()
        defer { open.finish() }
        let first = try session()
        try await until { first.downloads.canDownload }
        first.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await until { first.downloads.song("s1")?.progress ?? 0 > 0.3 }
        rainy.change { $0.knowsSession = false }
        await #expect(throws: APIError.self) { try await first.send(.me) }
        #expect(first.isSignedOut)
        #expect(first.downloads.pause == .signedOut)
        await first.close()

        rainy.change { $0.knowsSession = true }
        let second = try session(token: "test-another")
        try await until { second.downloads.song("s1")?.state == .finished }
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-"])
        #expect(rainy.server.requests.last { $0.path == "/api/download/s1" }?.headers["authorization"]
            == "Bearer test-another")
        await second.close()
    }

    /// What ends a download ends the session as well.
    @Test func aDownloadCanFindOutThatTheSessionIsOver() async throws {
        let session = try session()
        try await until { session.downloads.canDownload && session.downloads.isIdle }
        rainy.change { $0.knowsSession = false }
        session.downloads.download(FakeRainy.tracks[0])
        try await until { session.isSignedOut }
        #expect(session.downloads.pause == .signedOut)
        await session.close()
    }

    @Test func signingOutDoesNotWaitForADownload() async throws {
        let open = holdDownloads()
        defer { open.finish() }
        let time = ManualTime()
        let session = try session(time: time)
        try await until { session.downloads.canDownload }
        session.downloads.download(Album(id: "a1"))
        try await until { session.downloads.song("s1")?.progress ?? 0 > 0.3 }
        // Time stands still, so this only returns when nobody waits for anything.
        #expect(try await session.signOut())
        #expect(session.downloads.running.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: TestDirectory.url.path()))
        let next = await AccountStore.open(in: TestDirectory.url, patience: .zero)
        #expect(next.isLasting)
        #expect(try await next.savedDownloads().downloads.isEmpty)
        await next.close()
    }

    @Test func aSessionThatIsLetGoStopsItsDownloads() async throws {
        let open = holdDownloads()
        defer { open.finish() }
        weak var released: Downloads?
        do {
            let session = try session()
            try await until { session.downloads.canDownload }
            session.downloads.download(Album(id: "a1"))
            try await until { session.downloads.song("s1")?.progress ?? 0 > 0.3 }
            released = session.downloads
        }
        try await until { released == nil }
    }
}
