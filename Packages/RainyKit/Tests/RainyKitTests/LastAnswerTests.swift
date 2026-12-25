import Foundation
import RainyAPI
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyStore

/// What this device keeps of the server's answers, and what becomes of it.
@Suite(.ownDirectory)
@MainActor
struct LastAnswerTests {
    private let rainy: FakeRainy

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ["s1", "s2"]), FakeRainy.album("a2", ["s3"])]
            $0.playlists = [FakeRainy.SharedList(id: "p1", name: "Rain", trackIds: ["s1"])]
        }
    }

    private func session(
        in directory: URL? = nil, covers: URLCache? = nil,
        openStore: (@Sendable (URL) async -> AccountStore)? = nil
    ) async throws -> AccountSession {
        let directory = directory ?? TestDirectory.url
        let session = AccountSession(
            APIClient(try rainy.credential(), coverCache: covers), in: MemoryCredentials(), directory: directory,
            archive: TestDirectory.archive(in: directory), openStore: openStore ?? TestDirectory.openStore,
            engine: StubEngine(), controls: StubControls(), freeByteCount: { _ in nil }
        )
        await session.restoring.value
        return session
    }

    private func refuse(_ status: Int, _ code: String?) {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path.hasPrefix("/api/albums") else { return false }
                let body = code.map { #"{"error":{"code":"\#($0)","message":""}}"# }
                try await reply.send(status, json: body ?? "Bad Gateway")
                return true
            }
        }
    }

    // MARK: What is kept

    @Test func onlyWhoAsksForItFindsTheAnswerAgain() async throws {
        let session = try await session()
        _ = try await session.send(.album("a1"), keptAs: .album("a1"))
        _ = try await session.send(.album("a2"))
        await session.close()

        rainy.server.isOffline = true
        let next = try await self.session()
        #expect(await next.lastAnswer(to: .album("a1"))?.tracks.map(\.id) == ["s1", "s2"])
        #expect(await next.lastAnswer(to: .album("a2")) == nil)
        await next.close()
    }

    @Test func anotherAccountFindsNothing() async throws {
        let session = try await session(in: TestDirectory.url.appending(path: "first"))
        _ = try await session.send(.starred, keptAs: .starred)
        #expect(await session.lastAnswer(to: .starred) != nil)
        let other = try await self.session(in: TestDirectory.url.appending(path: "second"))
        #expect(await other.lastAnswer(to: .starred) == nil)
    }

    @Test func aStoreThatDoesNotLastKeepsNothing() async throws {
        let session = try await session(openStore: { .temporary(for: AccountDirectory(url: $0)) })
        _ = try await session.send(.album("a1"), keptAs: .album("a1"))
        #expect(await session.lastAnswer(to: .album("a1")) == nil)
    }

    @Test(arguments: [(404, "not_found"), (403, "forbidden")])
    func whatTheServerRefusesIsNotKept(status: Int, code: String) async throws {
        let session = try await session()
        _ = try await session.send(.album("a1"), keptAs: .album("a1"))
        refuse(status, code)
        await #expect(throws: APIError.self) { try await session.send(.album("a1"), keptAs: .album("a1")) }
        #expect(await session.lastAnswer(to: .album("a1")) == nil)
    }

    /// A proxy answers 404 for a server that is down, but not as Rainy does.
    @Test(arguments: [(500, "internal"), (503, nil), (429, "rate_limited"), (404, nil)] as [(Int, String?)])
    func aServerWithAProblemTakesNothingAway(status: Int, code: String?) async throws {
        let session = try await session()
        _ = try await session.send(.album("a1"), keptAs: .album("a1"))
        refuse(status, code)
        await #expect(throws: APIError.self) { try await session.send(.album("a1"), keptAs: .album("a1")) }
        rainy.server.isOffline = true
        await #expect(throws: APIError.self) { try await session.send(.album("a1"), keptAs: .album("a1")) }
        #expect(await session.lastAnswer(to: .album("a1")) != nil)
    }

    @Test func anAnswerThatCannotBeReadIsForgotten() async throws {
        let session = try await session(openStore: { [open = TestDirectory.openStore] directory in
            let store = await open(directory)
            try? await store.saveSnapshot(Data("from another version".utf8), of: Endpoint.album("a1").key)
            return store
        })
        #expect(await session.lastAnswer(to: .album("a1")) == nil)
        await session.close()
        let store = await TestDirectory.openStore(TestDirectory.url)
        #expect(try await store.snapshot(of: Endpoint.album("a1").key) == nil)
    }

    // MARK: Downloads

    private func pinned(_ store: AccountStore) async throws -> Set<String> {
        try await store.database.read { db in
            Set(try String.fetchAll(db, sql: "SELECT request FROM snapshot WHERE isPinned"))
        }
    }

    @Test func thePagesOfWhatIsDownloadedStay() async throws {
        rainy.change { $0.stars = ["track/s3"] }
        let pages = [Endpoint.album("a1").key, Endpoint.playlist("p1").key, Endpoint.starred.key]
        let run = try DownloadRun(rainy)
        try await run.start()
        run.downloads.download(Album(id: "a1"))
        run.downloads.download(try #require(rainy.now.playlists.first?.playlist))
        run.downloads.downloadFavorites()
        try await run.finish()
        let store = await run.store.value
        #expect(try await pinned(store).isSuperset(of: pages), "Nobody opened them")

        run.downloads.remove(.album("a1"))
        run.downloads.remove(.favorites)
        _ = await run.downloads.write { _ in }.value
        #expect(try await pinned(store).intersection(pages) == [Endpoint.playlist("p1").key])
        #expect(try await store.snapshot(of: Endpoint.album("a1").key) != nil, "It is like any other page now")
        run.downloads.removeAll()
        _ = await run.downloads.write { _ in }.value
        #expect(try await pinned(store).isDisjoint(with: pages))
        await run.end()
    }

    // MARK: Covers

    @Test func aCoverComesFromTheNearestPlace() async throws {
        rainy.change {
            $0.music.pictures = ["c1": Data("server".utf8), "c2": Data("server".utf8)]
            $0.intercept = { request, reply in
                guard request.path == "/api/cover/c1", request.query["size"] == "128" else { return false }
                let headers = ["Content-Type": "image/jpeg", "Cache-Control": "private, immutable"]
                try await reply.send(headers: headers, body: Data("small".utf8))
                return true
            }
        }
        let session = try await session(covers: URLCache(memoryCapacity: 1_000_000, diskCapacity: 0))
        #expect(try await session.cover("c1", size: 128) == Data("small".utf8))
        await session.close()
        let store = await TestDirectory.openStore(TestDirectory.url)
        try await store.saveCover(Data("device".utf8), as: "c1")
        let source = CoverSource(client: session.client, store: Task { store })
        #expect(try await source.picture("c1", size: 128) == Data("small".utf8), "The cache has this size")
        #expect(try await source.picture("c1", size: 512) == Data("device".utf8))
        #expect(rainy.count("GET /api/cover/c1") == 1)
        #expect(try await source.picture("c2", size: 512) == Data("server".utf8))
        rainy.server.isOffline = true
        #expect(try await source.picture("c1", size: 512) == Data("device".utf8))
        await #expect(throws: APIError.self) { try await source.picture("c2", size: 512) }
        rainy.server.isOffline = false
        #expect(try await source.picture("c2", size: 512) == Data("server".utf8), "It is asked for again")
    }

    // MARK: The connection is back

    @Test func aNetworkThatIsBackBringsNewContentAtOnce() async throws {
        let session = try await session()
        session.networkChanged(isAvailable: true)
        session.enterForeground()
        try await until { rainy.listenerCount == 1 }
        let version = session.libraryVersion
        session.networkChanged(isAvailable: true)
        #expect(session.libraryVersion == version, "It was there all the time")
        session.networkChanged(isAvailable: false)
        #expect(session.libraryVersion == version)
        session.networkChanged(isAvailable: true)
        #expect(session.libraryVersion == version + 1)
        try await until { rainy.count("GET /api/events") == 2 }
        await session.close()
    }
}
