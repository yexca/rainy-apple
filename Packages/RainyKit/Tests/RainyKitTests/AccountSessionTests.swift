import Foundation
import LoopbackServer
import RainyAPI
import RainyAudio
import RainyModel
import RainyPlayer
import RainyStore
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit

@Suite(.ownDirectory)
@MainActor
struct AccountSessionTests {
    private let rainy: FakeRainy
    private let credentials = MemoryCredentials()
    private let engine = StubEngine()
    private let controls = StubControls()
    private let id = UUID()

    init() async throws { rainy = try await FakeRainy() }

    /// A session as the app makes it after signing in, except for the sound and the lock screen.
    private func session(
        engine: (any AudioEngine)? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) throws -> AccountSession {
        let credential = try rainy.credential(id: id)
        try credentials.save(credential)
        return AccountSession(
            APIClient(credential), in: credentials, directory: TestDirectory.url,
            archive: TestDirectory.archive(in: TestDirectory.url), openStore: TestDirectory.openStore,
            engine: engine ?? self.engine, controls: controls,
            sleep: sleep
        )
    }

    private func hasFiles() -> Bool { FileManager.default.fileExists(atPath: TestDirectory.url.path()) }

    // MARK: The start

    @Test func theServersQueueComesBackPaused() async throws {
        rainy.change {
            $0.queue = .init(
                trackIds: ["t1", "t2"], segments: [0, 0], currentId: "t2", currentIndex: 1, positionMs: 800
            )
        }
        let session = try session()
        await session.restoring.value
        #expect(session.player.queue.count == 2)
        #expect(session.player.current?.title == "Song 2")
        #expect(session.player.clock.position(at: .now) == 0.8)
        #expect(session.player.phase == .paused)
        #expect(engine.loads.isEmpty)
    }

    // MARK: Events

    @Test func eventsReachTheScreens() async throws {
        let session = try session()
        session.enterForeground()
        try await until { rainy.listenerCount == 1 }
        #expect(session.libraryVersion == 0)
        rainy.announce("library", #"{"reason":"tags"}"#)
        try await until { session.libraryVersion == 1 }
        rainy.announce("nowPlaying", #"[{"userId":"u2","username":"guest","trackId":"t3","player":"web"}]"#)
        try await until { session.listeners.map(\.username) == ["guest"] }
        #expect(session.libraryVersion == 1)
    }

    @Test func aLostConnectionMayHaveHiddenAChange() async throws {
        let session = try session()
        session.enterForeground()
        try await until { rainy.listenerCount == 1 }
        rainy.closeEventStreams()
        try await until { session.libraryVersion == 1 }
        #expect(!session.isSignedOut)
    }

    @Test func inTheBackgroundThereAreNoEvents() async throws {
        let session = try session()
        session.enterForeground()
        session.enterForeground()
        try await until { rainy.listenerCount == 1 }
        #expect(rainy.count("GET /api/events") == 1)
        await session.enterBackground()
        rainy.announce("library", #"{"reason":"tags"}"#)
        try await Task.sleep(for: .milliseconds(200))
        #expect(session.libraryVersion == 0)

        session.enterForeground()
        #expect(session.libraryVersion == 1, "What happened in the meantime is unknown")
        try await until { rainy.count("GET /api/events") == 2 }
    }

    @Test func aPositionTheServerTookIsNoticed() async throws {
        var episode = Track(id: "e1")
        (episode.duration, episode.program) = (600, true)
        let session = try session()
        await session.restoring.value
        session.enterForeground()
        session.player.play([episode])
        try await until { engine.isLoaded }
        engine.report(.playing(at: 0))
        session.player.seek(to: 300)
        try await until { session.progress.positions == 1 }
        #expect(rainy.now.bookmarks == ["e1": 300_000])
        #expect(session.progress.plays == 0)

        // Nobody looks, and what was loaded is out of date anyway when they come back.
        await session.enterBackground()
        session.player.seek(to: 400)
        try await until { rainy.now.bookmarks == ["e1": 400_000] }
        try await Task.sleep(for: .milliseconds(100))
        #expect(session.progress.positions == 1)
        session.enterForeground()
        #expect(session.libraryVersion == 1)
    }

    // MARK: The session is over

    @Test func aSessionThatEndsElsewhereStopsPlayback() async throws {
        let session = try session()
        session.enterForeground()
        try await until { rainy.listenerCount == 1 }
        session.player.play([FakeRainy.tracks[0]])
        engine.report(.playing(at: 0))
        rainy.change { $0.knowsSession = false }
        rainy.closeEventStreams()
        try await until { session.isSignedOut }
        #expect(session.player.phase == .paused)
        #expect(session.player.queue.count == 1)

        let count = rainy.count("GET /api/events")
        session.enterForeground()
        try await Task.sleep(for: .milliseconds(200))
        #expect(rainy.count("GET /api/events") == count)
    }

    @Test func aRefusedStreamSaysSoToo() throws {
        let session = try session()
        session.player.play([FakeRainy.tracks[0]])
        #expect(!session.isSignedOut)
        engine.report(.failed(.unauthorized, at: 0))
        #expect(session.isSignedOut)
    }

    @Test func aRefusedRequestOfAScreenDoesToo() async throws {
        let session = try session()
        await session.restoring.value
        session.player.play([FakeRainy.tracks[0]])
        #expect(try await session.send(.me).username == "listener")
        await #expect(throws: APIError.self) { try await session.send(.track("gone")) }
        #expect(!session.isSignedOut)

        rainy.change { $0.knowsSession = false }
        await #expect(throws: APIError.self) { try await session.send(.me) }
        #expect(session.isSignedOut)
        #expect(session.player.phase == .paused)
    }

    // MARK: Signing out

    @Test func signingOutSavesThenEndsTheSessionAndLeavesNothing() async throws {
        let session = try session()
        session.enterForeground()
        await session.restoring.value
        try await until { rainy.listenerCount == 1 }
        session.player.play(Array(FakeRainy.tracks[0...1]))
        await session.enterBackground()
        #expect(hasFiles())
        session.player.addToQueue([FakeRainy.tracks[2]])

        #expect(try await session.signOut())
        #expect(rainy.now.queue.trackIds == ["t1", "t2", "t3"])
        #expect(rainy.requests.suffix(2) == ["PUT /api/queue", "POST /api/auth/logout"])
        #expect(!rainy.now.knowsSession)
        #expect(try credentials.credentials() == [])
        #expect(!hasFiles())
        #expect(!engine.isLoaded)
        #expect(controls.shown == nil)

        session.enterForeground()
        try await Task.sleep(for: .milliseconds(200))
        #expect(rainy.count("GET /api/events") == 1, "Nothing goes on")
        #expect(!session.isSignedOut, "The listener knows")
    }

    @Test func signingOutWorksWithoutAConnection() async throws {
        let session = try session()
        await session.restoring.value
        session.player.play([FakeRainy.tracks[0]])
        rainy.server.isOffline = true
        #expect(try await session.signOut() == false)
        #expect(try credentials.credentials() == [])
        #expect(!hasFiles())
        let next = await AccountStore.open(in: TestDirectory.url, patience: .zero)
        #expect(next.isLasting, "Nobody has the old one open")
        await next.close()
    }

    @Test func signingOutDoesNotWaitForeverForTheLastChange() async throws {
        let (alarm, ring) = AsyncStream<Never>.makeStream()
        let (server, answer) = AsyncStream<Never>.makeStream()
        defer { answer.finish() }
        let isSet = Mutex(false)
        let session = try session(sleep: { _ in
            isSet.withLock { $0 = true }
            for await _ in alarm {}
        })
        await session.restoring.value
        rainy.change {
            $0.intercept = { request, _ in
                if request.method == "PUT" { for await _ in server {} }
                return false
            }
        }
        session.player.play([FakeRainy.tracks[0]])
        let signingOut = Task { try await session.signOut() }
        try await until { isSet.withLock { $0 } && rainy.count("PUT /api/queue") == 1 }
        #expect(rainy.count("POST /api/auth/logout") == 0, "It does wait")

        ring.finish()
        #expect(try await signingOut.value)
        #expect(rainy.count("POST /api/auth/logout") == 1)
        #expect(rainy.now.queue.trackIds.isEmpty, "The change is still on its way")
    }

    @Test func withoutTheKeychainNothingIsSignedOut() async throws {
        let session = try session()
        session.player.play([FakeRainy.tracks[0]])
        credentials.isLocked = true
        await #expect(throws: CredentialStoreError.locked) { try await session.signOut() }
        #expect(rainy.count("POST /api/auth/logout") == 0)
        #expect(session.player.queue.count == 1)
        credentials.isLocked = false
        #expect(try await session.signOut())
    }

    // MARK: Closing

    @Test func theNextSessionOfAnAccountGoesOnWhereTheLastOneWas() async throws {
        let first = try session()
        await first.restoring.value
        first.player.play(Array(FakeRainy.tracks[0...2]), startingAt: 1)
        first.player.seek(to: 0.7)
        await first.close()
        #expect(first.player.queue.isEmpty)
        #expect(!engine.isLoaded)
        #expect(rainy.now.queue.trackIds == ["t1", "t2", "t3"])
        #expect(rainy.now.knowsSession)
        #expect(try credentials.credentials().count == 1)

        let second = try session(engine: StubEngine())
        await second.restoring.value
        #expect(second.player.queue.count == 3)
        #expect(second.player.current?.title == "Song 2")
        #expect(second.player.clock.position(at: .now) == 0.7)
        #expect(second.player.notices.serverQueue == nil, "It is this device's own")
        _ = try await second.signOut()
    }

    /// Only one of them may have the database, or both would write to it.
    @Test func aClosedSessionLetsTheNextOneHaveTheDirectory() async throws {
        let session = try session()
        await session.restoring.value
        let tooEarly = await AccountStore.open(in: TestDirectory.url, patience: .zero)
        #expect(!tooEarly.isLasting)
        await session.close()
        let next = await AccountStore.open(in: TestDirectory.url, patience: .zero)
        #expect(next.isLasting)
        await next.close()
    }

    @Test func aSessionThatIsLetGoIsFreed() async throws {
        weak var released: AccountSession?
        do {
            let session = try session()
            session.enterForeground()
            session.player.play([FakeRainy.tracks[0]])
            try await until { rainy.listenerCount == 1 }
            released = session
        }
        try await until { released == nil }
    }

    // MARK: Everything together

    /// The real engine, muted, plays what the API client asks for and the player decides.
    @Test func aListIsPlayedCountedAndSaved() async throws {
        let session = try session(engine: QueuePlayerEngine.muted(APIClient(rainy.credential())))
        await session.restoring.value
        session.player.play(Array(FakeRainy.tracks[0...1]))
        #expect(session.player.phase == .loading)
        try await until("the first song") { session.player.phase == .playing }
        #expect(controls.shown?.title == "Song 1")
        try await until("the second song") { session.player.currentIndex == 1 && session.player.phase == .playing }
        try await until("the end") { session.player.phase == .paused }
        try await until("both plays") { rainy.now.plays.map(\.trackId) == ["t1", "t2"] }
        #expect(session.player.notices.failure == nil)

        await session.enterBackground()
        #expect(rainy.now.queue.trackIds == ["t1", "t2"])
        #expect(rainy.now.queue.currentIndex == 1)

        // The player cannot send the header that every other request has.
        let streams = rainy.server.requests.filter { $0.path.hasPrefix("/api/stream/") }
        #expect(streams.allSatisfy { $0.headers["cookie"] == "rainy_session=synthetic" })
        #expect(streams.allSatisfy { $0.query == ["format": "raw"] })
        let others = rainy.server.requests.filter { !$0.path.hasPrefix("/api/stream/") }
        #expect(others.allSatisfy { $0.headers["authorization"] == "Bearer synthetic" && $0.headers["cookie"] == nil })
        _ = try await session.signOut()
    }
}
