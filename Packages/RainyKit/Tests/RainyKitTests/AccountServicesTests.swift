import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit

@Suite(.ownDirectory)
@MainActor
struct AccountServicesTests {
    private let rainy: FakeRainy
    private let services: AccountServices
    private let start = Date(timeIntervalSince1970: 1_700_000_000.123)

    init() async throws {
        rainy = try await FakeRainy()
        services = Self.services(for: APIClient(try rainy.credential()))
    }

    private static func services(for client: APIClient) -> AccountServices {
        let open = TestDirectory.openStore
        let store = Task { [directory = TestDirectory.url] in await open(directory) }
        let outbox = Outbox(client, store: store, now: { .now }, sleep: { try await Task.sleep(for: $0) })
        let downloads = Downloads(
            client, store: store, outbox: outbox, canPlay: { _ in true }, now: { .now },
            sleep: { try await Task.sleep(for: $0) }
        )
        return AccountServices(
            client: client, outbox: outbox, downloads: downloads,
            connection: Connection(outbox: outbox, downloads: downloads)
        )
    }

    /// Answers every request with a status.
    private func fail(with status: Int, headers: [String: String] = [:]) {
        rainy.change {
            $0.intercept = { _, reply in
                try await reply.send(status, headers: headers)
                return true
            }
        }
    }

    // MARK: Is the server there?

    @Test func theServerIsReachableWhenItKnowsTheUser() async {
        #expect(await services.checkServer() == .reachable)
        rainy.change { $0.knowsSession = false }
        #expect(await services.checkServer() == .signedOut)
        rainy.server.isOffline = true
        #expect(await services.checkServer() == .unreachable)
    }

    /// A proxy answers for a server that is down, and not always with a 5xx.
    @Test(arguments: [302, 401, 403, 404, 429, 502, 503])
    func anotherAnswerIsNotTheServer(status: Int) async {
        fail(with: status)
        #expect(await services.checkServer() == .unreachable)
    }

    // MARK: What the server is told

    @Test func aPlayCarriesTheTimeItStarted() async {
        await services.submitPlay(of: "t1", startedAt: start)
        await services.outbox.flush()
        #expect(rainy.now.plays == [.init(trackId: "t1", playedAt: 1_700_000_000_123, client: AccountServices.name)])
    }

    @Test func bookmarksAreInSeconds() async throws {
        #expect(try await services.bookmark(for: "t1") == nil)
        try await services.setBookmark(12.3456, for: "t1")
        await services.outbox.flush()
        #expect(rainy.now.bookmarks == ["t1": 12_346])
        #expect(try await services.bookmark(for: "t1") == 12.346)
        try await services.setBookmark(nil, for: "t1")
        await services.outbox.flush()
        #expect(rainy.now.bookmarks == [:])
    }

    @Test func aPositionTheServerDoesNotHaveGoesBeforeItsOwn() async throws {
        rainy.change { $0.bookmarks = ["e1": 90_000, "e2": 90_000] }
        rainy.server.isOffline = true
        try await services.setBookmark(45, for: "e1")
        try await services.setBookmark(nil, for: "e2")
        #expect(try await services.bookmark(for: "e1") == 45)
        #expect(try await services.bookmark(for: "e2") == nil)
        await #expect(throws: ServiceError.self) { try await services.bookmark(for: "e3") }
    }

    /// Any answer tells that the server is there.
    @Test func whatIsWaitingGoesWithTheNextRequestThatWorks() async throws {
        rainy.server.isOffline = true
        await services.submitPlay(of: "t1", startedAt: start)
        await services.outbox.flush()
        rainy.server.isOffline = false
        _ = try await services.bookmark(for: "e1")
        try await until { rainy.now.plays.count == 1 }
    }

    // MARK: Everything else

    @Test func aTrackThatIsGoneHasNoSegments() async throws {
        #expect(try await services.segments(of: "gone") == [])
        fail(with: 500)
        await #expect(throws: ServiceError.failed) { try await services.segments(of: "t1") }
    }

    @Test func aBusyServerSaysWhenToAskAgain() async {
        fail(with: 503, headers: ["Retry-After": "7"])
        await #expect(throws: ServiceError.busy(retryAfter: 7)) { try await services.loudness(of: "t1") }
        fail(with: 503)
        await #expect(throws: ServiceError.failed) { try await services.loudness(of: "t1") }
    }

    @Test func aDemoServerIsNotAskedToChangeAnything() async throws {
        let services = Self.services(for: APIClient(try rainy.credential(token: nil)))
        await services.reportNowPlaying("t1")
        await services.submitPlay(of: "t1", startedAt: start)
        try await services.setBookmark(10, for: "t1")
        try await services.setBookmark(nil, for: "t1")
        try await services.saveQueue(ServerQueueUpdate(
            trackIds: ["t1"], segments: [0], currentId: "t1", currentIndex: 0, positionMs: 0
        ))
        await services.outbox.flush()
        #expect(rainy.requests == [])
    }
}
