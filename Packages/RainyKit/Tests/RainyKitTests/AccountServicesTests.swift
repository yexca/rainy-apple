import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import RainyPlayer
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit

struct AccountServicesTests {
    private let rainy: FakeRainy
    private let services: AccountServices
    private let start = Date(timeIntervalSince1970: 1_700_000_000.123)

    init() async throws {
        rainy = try await FakeRainy()
        services = AccountServices(client: APIClient(try rainy.credential()), pauses: [.zero, .milliseconds(20)])
    }

    /// Answers every request with a status, for as long as `isAffected` says so.
    private func fail(with status: Int, headers: [String: String] = [:], _ isAffected: @escaping @Sendable () -> Bool) {
        rainy.change {
            $0.intercept = { _, reply in
                guard isAffected() else { return false }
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
        fail(with: status) { true }
        #expect(await services.checkServer() == .unreachable)
    }

    // MARK: Plays

    @Test func aPlayIsSentOnceWithTheTimeItStarted() async {
        await services.submitPlay(of: "t1", startedAt: start)
        #expect(rainy.now.plays == [.init(trackId: "t1", playedAt: 1_700_000_000_123, client: AccountServices.name)])
        #expect(rainy.requests == ["POST /api/scrobble"])
    }

    @Test func aPlayWhoseAnswerWasLostIsNotCountedTwice() async {
        let isFirst = Mutex(true)
        rainy.change {
            $0.plays = [.init(trackId: "t2", playedAt: 1_700_000_000_123, client: "Another app")]
            $0.intercept = { [rainy] request, reply in
                guard request.path == "/api/scrobble", isFirst.withLock({ $0 }) else { return false }
                isFirst.withLock { $0 = false }
                rainy.change { $0.plays.append(.init(trackId: "t1", playedAt: 1_700_000_000_123, client: "")) }
                reply.cut()
                return true
            }
        }
        await services.submitPlay(of: "t1", startedAt: start)
        #expect(rainy.now.plays.map(\.trackId) == ["t2", "t1"])
        #expect(rainy.requests == ["POST /api/scrobble", "GET /api/listening/history"])
    }

    /// Some proxies answer 404 while the server's container is restarted.
    @Test(arguments: [404, 502])
    func aPlayThatDidNotArriveIsSentAgain(status: Int) async {
        let failures = Mutex(2)
        fail(with: status) {
            failures.withLock { left in
                left -= 1
                return left >= 0
            }
        }
        await services.submitPlay(of: "t1", startedAt: start)
        #expect(rainy.now.plays.map(\.trackId) == ["t1"])
        #expect(rainy.requests == [
            "POST /api/scrobble", "GET /api/listening/history", "GET /api/listening/history", "POST /api/scrobble",
        ])
    }

    @Test func aPlayTheServerRefusesIsGivenUp() async {
        rainy.change {
            $0.intercept = { _, reply in
                try await reply.send(404, json: #"{"error":{"code":"not_found","message":""}}"#)
                return true
            }
        }
        await services.submitPlay(of: "gone", startedAt: start)
        #expect(rainy.requests == ["POST /api/scrobble"])
    }

    @Test func aPlayIsGivenUpWhenTheServerStaysAway() async {
        rainy.server.isOffline = true
        await services.submitPlay(of: "t1", startedAt: start)
        #expect(rainy.now.plays == [])
    }

    // MARK: Everything else

    @Test func bookmarksAreInSeconds() async throws {
        #expect(try await services.bookmark(for: "t1") == nil)
        try await services.setBookmark(12.3456, for: "t1")
        #expect(rainy.now.bookmarks == ["t1": 12_346])
        #expect(try await services.bookmark(for: "t1") == 12.346)
        try await services.setBookmark(nil, for: "t1")
        #expect(rainy.now.bookmarks == [:])
    }

    @Test func onlyWhatTheServerTookIsProgress() async throws {
        let changes = Mutex<[ListeningProgress.Change]>([])
        let services = AccountServices(client: services.client, pauses: [.zero]) { change in
            changes.withLock { $0.append(change) }
        }
        try await services.setBookmark(10, for: "t1")
        await services.submitPlay(of: "t1", startedAt: start)
        try await services.setBookmark(nil, for: "t1")
        #expect(changes.withLock { $0 } == [.position, .play, .position])

        fail(with: 403) { true }
        await #expect(throws: ServiceError.self) { try await services.setBookmark(10, for: "t1") }
        await services.submitPlay(of: "t1", startedAt: start)
        #expect(changes.withLock { $0.count } == 3)
    }

    @Test func aTrackThatIsGoneHasNoSegments() async throws {
        #expect(try await services.segments(of: "gone") == [])
        fail(with: 500) { true }
        await #expect(throws: ServiceError.failed) { try await services.segments(of: "t1") }
    }

    @Test func aBusyServerSaysWhenToAskAgain() async {
        fail(with: 503, headers: ["Retry-After": "7"]) { true }
        await #expect(throws: ServiceError.busy(retryAfter: 7)) { try await services.loudness(of: "t1") }
        fail(with: 503) { true }
        await #expect(throws: ServiceError.failed) { try await services.loudness(of: "t1") }
    }

    @Test func aDemoServerIsNotAskedToChangeAnything() async throws {
        let services = AccountServices(client: APIClient(try rainy.credential(token: nil)))
        await services.reportNowPlaying("t1")
        await services.submitPlay(of: "t1", startedAt: start)
        try await services.setBookmark(10, for: "t1")
        try await services.setBookmark(nil, for: "t1")
        try await services.saveQueue(ServerQueueUpdate(
            trackIds: ["t1"], segments: [0], currentId: "t1", currentIndex: 0, positionMs: 0
        ))
        #expect(rainy.requests == [])
    }
}
