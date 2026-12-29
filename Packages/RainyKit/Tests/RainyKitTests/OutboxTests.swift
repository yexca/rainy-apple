import Foundation
import LoopbackServer
import RainyAPI
import RainyModel
import RainyStore
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit

@Suite(.ownDirectory)
@MainActor
struct OutboxTests {
    private let rainy: FakeRainy
    private let time = ManualTime()

    init() async throws { rainy = try await FakeRainy() }

    /// The outbox of one start of the app. `end` ends the app in the middle of whatever it does.
    @MainActor
    private final class Run {
        let outbox: Outbox
        let store: Task<AccountStore, Never>
        private(set) var answers: [Outbox.Answer] = []
        private(set) var isSignedOut = false

        init(_ client: APIClient, _ time: ManualTime) {
            let open = TestDirectory.openStore
            let store = Task { [directory = TestDirectory.url] in await open(directory) }
            self.store = store
            outbox = Outbox(client, store: store, now: { time.now }, sleep: time.sleep)
            outbox.onAnswer = { [weak self] in self?.answers.append($1) }
            outbox.onSignedOut = { [weak self] in self?.isSignedOut = true }
        }

        func end() async {
            await outbox.stop()
            await store.value.close()
        }
    }

    private func start(token: String? = "synthetic") throws -> Run {
        Run(APIClient(try rainy.credential(token: token)), time)
    }

    /// What the next start of the app would find.
    private func kept() async -> [Change] {
        let store = await AccountStore.open(in: TestDirectory.url)
        let changes = (try? await store.changes()) ?? []
        await store.close()
        return changes
    }

    /// Answers the first requests to a path with something else than Rainy would.
    private func intercept(
        _ path: String, times: Int = .max,
        _ answer: @escaping @Sendable (LoopbackServer.Request, LoopbackServer.Reply) async throws -> Void
    ) {
        let left = Mutex(times)
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == path, left.withLock({ $0 -= 1; return $0 >= 0 }) else { return false }
                try await answer(request, reply)
                return true
            }
        }
    }

    private func plays() -> [Track.ID] { rainy.now.plays.map(\.trackId) }

    // MARK: Without a connection

    @Test func whatHappenedOfflineIsSentOnceAfterTheNextStart() async throws {
        rainy.server.isOffline = true
        let first = try start()
        let began = time.now - 200
        await first.outbox.add(.play("t1"), at: began)
        await first.outbox.add(.play("t1"), at: began + 100)
        await first.outbox.setStar("t2" as Track.ID, true)
        await first.outbox.setStar("a1" as Album.ID, true)
        await first.outbox.add(.position("e1", milliseconds: 30_000))
        await first.outbox.add(.position("e1", milliseconds: 45_000))
        #expect(first.outbox.changes.count == 5)
        await first.outbox.flush()
        #expect(first.outbox.changes.count == 5)
        #expect(first.answers.isEmpty)
        await first.end()

        rainy.server.isOffline = false
        let second = try start()
        await second.outbox.flush()
        #expect(second.outbox.changes.isEmpty)
        #expect(rainy.now.plays.map(\.playedAt) == [began, began + 100].map(\.millisecondsSince1970))
        #expect(rainy.now.stars == ["track/t2", "album/a1"])
        #expect(rainy.now.bookmarks == ["e1": 45_000])
        let requests = rainy.requests
        await second.end()

        let third = try start()
        await third.outbox.flush()
        #expect(rainy.requests == requests)
        await third.end()
    }

    @Test func itIsSentInTheOrderItHappened() async throws {
        rainy.server.isOffline = true
        let run = try start()
        await run.outbox.add(.position("e1", milliseconds: 1000))
        await run.outbox.setStar("t1" as Track.ID, true)
        await run.outbox.add(.play("t1"))
        await run.outbox.add(.position("e1", milliseconds: nil))
        await run.outbox.flush()
        rainy.server.isOffline = false
        await run.outbox.flush()
        #expect(rainy.requests.filter { !$0.hasPrefix("GET") } == [
            "POST /api/star", "POST /api/scrobble", "DELETE /api/bookmarks/e1",
        ])
        await run.end()
    }

    // MARK: Plays

    @Test func aPlayIsSentAtOnceWithTheTimeItStarted() async throws {
        let run = try start()
        await run.outbox.add(.play("t1"), at: Date(timeIntervalSince1970: 1_700_000_000.1234))
        await run.outbox.flush()
        #expect(rainy.now.plays == [.init(trackId: "t1", playedAt: 1_700_000_000_123, client: AccountServices.name)])
        #expect(rainy.requests == ["POST /api/scrobble"])
        #expect(run.answers == [.taken])
        await run.end()
        #expect(await kept().isEmpty)
    }

    @Test func aPlayWhoseAnswerWasLostIsNotCountedTwice() async throws {
        let began = time.now - 100
        rainy.change {
            $0.plays = [.init(trackId: "t2", playedAt: began.millisecondsSince1970, client: "Another app")]
        }
        intercept("/api/scrobble", times: 1) { [rainy] _, reply in
            rainy.change { $0.plays.append(.init(trackId: "t1", playedAt: began.millisecondsSince1970, client: "")) }
            reply.cut()
        }
        let run = try start()
        await run.outbox.add(.play("t1"), at: began)
        try await until { time.sleeperCount == 1 }
        #expect(run.answers.isEmpty)
        time.pass(2)
        try await until { run.outbox.changes.isEmpty }
        #expect(plays() == ["t2", "t1"])
        #expect(rainy.requests == ["POST /api/scrobble", "GET /api/listening/history"])
        #expect(run.answers == [.taken])
        await run.end()
    }

    /// The server has recorded the play, and the app ends before it can forget it.
    @Test func aPlayIsNotSentAgainWhenTheAppEndedInBetween() async throws {
        let (never, _) = AsyncStream<Never>.makeStream()
        intercept("/api/scrobble", times: 1) { [rainy] request, _ in
            let time = try JSONDecoder().decode(Scrobble.self, from: request.body).time
            rainy.change { $0.plays.append(.init(trackId: "t1", playedAt: time, client: "")) }
            for await _ in never {}
        }
        let first = try start()
        await first.outbox.add(.play("t1"))
        await first.outbox.add(.play("t2"), at: time.now + 1)
        try await until { plays() == ["t1"] }
        await first.end()
        #expect(await kept().map { $0.attemptedAt != nil } == [true, false], "Of one at most nobody knows")

        let second = try start()
        await second.outbox.flush()
        #expect(plays() == ["t1", "t2"])
        #expect(second.answers == [.taken, .taken])
        await second.end()
    }

    private struct Scrobble: Decodable { let time: Int64 }

    @Test func aPlayThatIsNotInTheHistoryIsSentAgain() async throws {
        intercept("/api/scrobble", times: 1) { _, reply in reply.cut() }
        let run = try start()
        await run.outbox.add(.play("t1"))
        try await until { time.sleeperCount == 1 }
        time.pass(2)
        try await until { run.outbox.changes.isEmpty }
        #expect(plays() == ["t1"])
        #expect(rainy.requests == ["POST /api/scrobble", "GET /api/listening/history", "POST /api/scrobble"])
        await run.end()
    }

    // MARK: Answers

    @Test func whatIsGoneFromTheServerIsGivenUp() async throws {
        rainy.change { $0.gone = ["x"] }
        let run = try start()
        await run.outbox.add(.play("x"))
        await run.outbox.setStar("x" as Track.ID, true)
        await run.outbox.add(.position("x", milliseconds: 1000))
        await run.outbox.add(.play("t1"))
        await run.outbox.flush()
        let refused = Outbox.Answer.refused(.server(status: 404, code: .notFound, retryAfter: nil))
        #expect(run.answers == [refused, refused, refused, .taken])
        #expect(run.outbox.star(type: "track", id: "x") == nil)
        #expect(run.outbox.position(in: "x") == nil)
        #expect(!run.outbox.hasPlay(of: "x", since: 0))
        await run.end()
        #expect(await kept().isEmpty)
    }

    /// The first three are Rainy's own. The others come from a proxy in front of a server that is down.
    @Test(arguments: [
        (429, #"{"error":{"code":"rate_limited","message":""}}"#),
        (500, #"{"error":{"code":"internal","message":""}}"#),
        (503, #"{"error":{"code":"unavailable","message":""}}"#),
        (502, ""), (404, "<html>"), (401, ""), (302, ""), (200, "<html>"),
    ])
    func aServerThatIsAwayIsWaitedFor(status: Int, body: String) async throws {
        rainy.change {
            $0.intercept = { _, reply in
                try await reply.send(status, body: Data(body.utf8))
                return true
            }
        }
        let run = try start()
        await run.outbox.add(.play("t1"))
        await run.outbox.setStar("t1" as Track.ID, true)
        await run.outbox.flush()
        #expect(run.outbox.changes.count == 2)
        #expect(!run.isSignedOut)
        #expect(!rainy.requests.contains("POST /api/star"), "The first one that fails stops the others")
        rainy.change { $0.intercept = nil }
        await run.outbox.flush()
        #expect(plays() == ["t1"])
        #expect(rainy.now.stars == ["track/t1"])
        await run.end()
    }

    @Test func afterTheSessionIsOverTheNextOneSendsIt() async throws {
        rainy.change { $0.knowsSession = false }
        let first = try start()
        await first.outbox.add(.play("t1"))
        try await until { first.isSignedOut }
        let count = rainy.requests.count
        await first.outbox.add(.play("t2"), at: time.now + 1)
        await first.outbox.flush()
        #expect(rainy.requests.count == count)
        #expect(time.sleeperCount == 0)
        #expect(first.outbox.changes.count == 2)
        await first.end()

        rainy.change { $0.knowsSession = true }
        let second = try start()
        await second.outbox.flush()
        #expect(plays() == ["t1", "t2"])
        await second.end()
    }

    // MARK: Trying again

    @Test func thePausesBecomeLonger() async throws {
        rainy.server.isOffline = true
        let run = try start()
        await run.outbox.add(.play("t1"))
        for pause in [2, 8, 30, 120, 300, 300] as [TimeInterval] {
            try await until { time.sleeperCount == 1 }
            #expect(time.pauses.last == .seconds(pause))
            time.pass(pause - 1)
            try await Task.sleep(for: .milliseconds(10))
            #expect(time.sleeperCount == 1)
            let count = time.pauses.count
            time.pass(1)
            try await until { time.pauses.count == count + 1 }
        }
        // Something new is tried at once, and that says nothing about the server.
        await run.outbox.add(.play("t2"))
        try await until { time.pauses.count == 8 && time.sleeperCount == 1 }
        #expect(time.pauses.last == .seconds(300))
        // A sign of life does.
        run.outbox.wake()
        try await until { time.pauses.count == 9 && time.sleeperCount == 1 }
        #expect(time.pauses.last == .seconds(2))
        await run.end()
        try await until { time.sleeperCount == 0 }
    }

    // MARK: The last one counts

    @Test func aStarThatWasTakenBackOfflineDoesNotAppear() async throws {
        rainy.server.isOffline = true
        let run = try start()
        await run.outbox.setStar("t1" as Track.ID, true)
        #expect(run.outbox.star(type: "track", id: "t1") == true)
        await run.outbox.setStar("t1" as Track.ID, false)
        #expect(run.outbox.star(type: "track", id: "t1") == false)
        await run.outbox.flush()
        rainy.server.isOffline = false
        await run.outbox.flush()
        #expect(rainy.now.stars.isEmpty)
        #expect(rainy.count("POST /api/star") == 1)
        await run.end()
    }

    @Test(arguments: [2, 3, 8, 9])
    func ofManyTapsTheLastOneStays(taps: Int) async throws {
        let run = try start()
        // Nobody waits for the one before.
        let all = (1...taps).map { tap in Task { await run.outbox.setStar("t1" as Track.ID, tap % 2 == 1) } }
        for tap in all { await tap.value }
        await run.outbox.flush()
        #expect(rainy.now.stars == (taps % 2 == 1 ? ["track/t1"] : []))
        #expect(run.outbox.changes.isEmpty)
        await run.end()
        #expect(await kept().isEmpty)
    }

    @Test func aChangeDuringTheRequestIsSentAfterIt() async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, _ in
                if request.path == "/api/star" { for await _ in gate {} }
                return false
            }
        }
        let run = try start()
        await run.outbox.setStar("t1" as Track.ID, true)
        try await until { rainy.count("POST /api/star") == 1 }
        await run.outbox.setStar("t1" as Track.ID, false)
        await run.outbox.setStar("t2" as Track.ID, true)
        #expect(run.outbox.star(type: "track", id: "t1") == false)
        open.finish()
        await run.outbox.flush()
        #expect(rainy.now.stars == ["track/t2"])
        #expect(rainy.count("POST /api/star") == 3)
        await run.end()
        #expect(await kept().isEmpty)
    }

    /// The first request is refused only after the listener thought better of it.
    @Test func aRefusalOfWhatWasTakenBackIsNoNews() async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        intercept("/api/star", times: 1) { _, reply in
            for await _ in gate {}
            try await reply.send(404, json: #"{"error":{"code":"not_found","message":""}}"#)
        }
        let run = try start()
        await run.outbox.setStar("t1" as Track.ID, true)
        try await until { rainy.count("POST /api/star") == 1 }
        await run.outbox.setStar("t1" as Track.ID, false)
        open.finish()
        await run.outbox.flush()
        #expect(run.answers == [.taken])
        await run.end()
    }

    @Test func manyStarsAtOnceAllArrive() async throws {
        let run = try start()
        let ids = (1...60).map { Track.ID("s\($0)") }
        let all = ids.map { id in Task { await run.outbox.setStar(id, true) } }
        for tap in all { await tap.value }
        await run.outbox.flush()
        #expect(rainy.now.stars == Set(ids.map { "track/\($0)" }))
        #expect(rainy.count("POST /api/star") == ids.count)
        await run.end()
    }

    /// The database is still opening, and has something about the same item from last time.
    @Test func aTapRightAfterTheStartWinsOverLastTime() async throws {
        rainy.server.isOffline = true
        let first = try start()
        await first.outbox.setStar("t1" as Track.ID, true)
        await first.outbox.setStar("t2" as Track.ID, true)
        await first.end()
        let second = try start()
        async let tap: Void = second.outbox.setStar("t1" as Track.ID, false)
        await Task.yield()
        #expect(second.outbox.star(type: "track", id: "t1") == false)
        await tap
        #expect(second.outbox.star(type: "track", id: "t2") == true)
        // A try that began without the server would be the one the next line waits for.
        await second.outbox.flush()
        rainy.server.isOffline = false
        await second.outbox.flush()
        #expect(rainy.now.stars == ["track/t2"])
        #expect(rainy.count("POST /api/star") == 2, "The old one is not sent")
        await second.end()
    }

    // MARK: Positions

    /// The listener went on with another device while this one was offline.
    @Test(arguments: [45_000, nil] as [Int64?])
    func aNewerPositionOfTheServerStays(milliseconds: Int64?) async throws {
        rainy.server.isOffline = true
        let run = try start()
        await run.outbox.add(.position("e1", milliseconds: milliseconds))
        let date = (time.now + 30).millisecondsSince1970
        rainy.change { ($0.bookmarks["e1"], $0.bookmarkDates["e1"]) = (90_000, date) }
        await run.outbox.flush()
        let number = run.outbox.answers
        time.pass(61)
        rainy.server.isOffline = false
        await run.outbox.flush()
        #expect(rainy.now.bookmarks == ["e1": 90_000])
        #expect(run.answers == [.outdated])
        #expect(run.outbox.position(in: "e1") == nil)
        #expect(run.outbox.position(in: "e1", since: number) == .some(90), "A page may still show an older one")
        await run.end()
        #expect(await kept().isEmpty)
    }

    @Test func anOlderPositionOfTheServerIsReplaced() async throws {
        rainy.server.isOffline = true
        let run = try start()
        let date = (time.now - 1).millisecondsSince1970
        rainy.change { ($0.bookmarks["e1"], $0.bookmarkDates["e1"]) = (90_000, date) }
        await run.outbox.add(.position("e1", milliseconds: 45_000))
        await run.outbox.flush()
        time.pass(3600)
        rainy.server.isOffline = false
        await run.outbox.flush()
        #expect(rainy.now.bookmarks == ["e1": 45_000])
        #expect(run.answers == [.taken])
        await run.end()
    }

    /// What the server has is newer by its date, and still from this device: it was long on its way, or the server's
    /// clock is ahead.
    @Test(arguments: [45_000, nil] as [Int64?], [1, 90] as [TimeInterval])
    func anOwnPositionIsNotThatOfAnotherDevice(milliseconds: Int64?, isAhead: TimeInterval) async throws {
        intercept("/api/bookmarks/e1", times: 1) { [rainy, time] _, reply in
            let date = (time.now + isAhead).millisecondsSince1970
            rainy.change { ($0.bookmarks["e1"], $0.bookmarkDates["e1"]) = (30_000, date) }
            rainy.server.isOffline = true
            reply.cut()
        }
        let run = try start()
        await run.outbox.add(.position("e1", milliseconds: 30_000))
        try await until { rainy.now.bookmarks["e1"] != nil }
        await run.outbox.add(.position("e1", milliseconds: milliseconds))
        await run.outbox.flush()
        time.pass(120)
        rainy.server.isOffline = false
        await run.outbox.flush()
        #expect(rainy.now.bookmarks["e1"] == milliseconds)
        #expect(run.answers == [.taken])
        await run.end()
    }

    /// Only the first one arrived, and its answer was lost. The next one was sent as well, without an answer.
    @Test func whatTheServerHasCanBeAnyOfTheOwnPositions() async throws {
        intercept("/api/bookmarks/e1", times: 1) { [rainy, time] _, reply in
            let date = (time.now + 90).millisecondsSince1970
            rainy.change { ($0.bookmarks["e1"], $0.bookmarkDates["e1"]) = (30_000, date) }
            rainy.server.isOffline = true
            reply.cut()
        }
        let run = try start()
        await run.outbox.add(.position("e1", milliseconds: 30_000))
        await run.outbox.flush()
        await run.outbox.add(.position("e1", milliseconds: 45_000))
        await run.outbox.flush()
        time.pass(120)
        rainy.server.isOffline = false
        await run.outbox.flush()
        #expect(rainy.now.bookmarks["e1"] == 45_000)
        #expect(run.answers == [.taken])
        await run.end()
    }

    @Test func aFreshPositionIsSentWithoutAQuestion() async throws {
        let date = (time.now + 1000).millisecondsSince1970
        rainy.change { ($0.bookmarks["e1"], $0.bookmarkDates["e1"]) = (90_000, date) }
        let run = try start()
        await run.outbox.add(.position("e1", milliseconds: 45_000))
        await run.outbox.flush()
        #expect(rainy.requests == ["PUT /api/bookmarks/e1"])
        #expect(rainy.now.bookmarks == ["e1": 45_000])
        await run.end()
    }

    @Test func whatTheServerTookIsKnownUntilItIsAskedAgain() async throws {
        let run = try start()
        #expect(run.outbox.position(in: "e1", since: 0) == nil)
        await run.outbox.add(.position("e1", milliseconds: 45_000))
        await run.outbox.add(.play("e1"))
        await run.outbox.flush()
        #expect(run.outbox.position(in: "e1", since: 0) == .some(45))
        #expect(run.outbox.hasPlay(of: "e1", since: 0))
        #expect(run.outbox.position(in: "e1", since: run.outbox.answers) == nil)
        #expect(!run.outbox.hasPlay(of: "e1", since: run.outbox.answers))
        await run.outbox.add(.position("e1", milliseconds: nil))
        await run.outbox.flush()
        #expect(run.outbox.position(in: "e1", since: 1) == .some(nil))
        await run.end()
    }

    // MARK: No room

    @Test func aFullDiskKeepsNothingFromBeingSent() async throws {
        let run = try start()
        await run.outbox.load()
        try await run.store.value.fill()
        await run.outbox.add(.play("t1"))
        await run.outbox.setStar("t1" as Track.ID, true)
        await run.outbox.flush()
        #expect(plays() == ["t1"])
        #expect(rainy.now.stars == ["track/t1"])
        #expect(run.outbox.changes.isEmpty)
        await run.end()
    }

    @Test func aDatabaseThatStoppedWorkingKeepsNothingFromBeingSent() async throws {
        let run = try start()
        await run.outbox.load()
        await run.store.value.close()
        await run.outbox.add(.play("t1"))
        await run.outbox.setStar("t1" as Track.ID, true)
        await run.outbox.flush()
        #expect(plays() == ["t1"])
        #expect(rainy.now.stars == ["track/t1"])
        await run.end()
    }

    /// Nobody could tell after a restart that it was sent.
    @Test func aPlayWaitsForRoomToRememberThatItWasSent() async throws {
        rainy.server.isOffline = true
        let run = try start()
        await run.outbox.add(.play("t1"))
        await run.outbox.setStar("t1" as Track.ID, true)
        await run.outbox.flush()
        let store = await run.store.value
        try await store.fill()
        rainy.server.isOffline = false
        await run.outbox.flush()
        #expect(plays().isEmpty)
        // It is in nobody's way: what comes now is only in memory, and would be lost.
        await run.outbox.add(.play("t2"))
        await run.outbox.flush()
        #expect(plays() == ["t2"])
        #expect(rainy.now.stars == ["track/t1"])
        try await store.makeRoom()
        await run.outbox.flush()
        #expect(plays() == ["t2", "t1"])
        await run.end()
    }

    /// The disk was full when the listener thought better of it, so the database still has what was before.
    @Test func whatWasTakenBackWithAFullDiskDoesNotReturn() async throws {
        rainy.server.isOffline = true
        let first = try start()
        await first.outbox.setStar("t1" as Track.ID, true)
        await first.outbox.add(.position("e1", milliseconds: 45_000))
        let store = await first.store.value
        try await store.fill()
        await first.outbox.setStar("t1" as Track.ID, false)
        await first.outbox.add(.position("e1", milliseconds: nil))
        // A try that began without the server would be the one the next line waits for.
        await first.outbox.flush()
        rainy.server.isOffline = false
        await first.outbox.flush()
        #expect(first.outbox.changes.isEmpty)
        try await store.makeRoom()
        await first.end()
        #expect(await kept().isEmpty)
    }

    // MARK: A demo

    @Test func aDemoKeepsAndSendsNothing() async throws {
        let run = try start(token: nil)
        await run.outbox.add(.play("t1"))
        await run.outbox.setStar("t1" as Track.ID, true)
        await run.outbox.add(.position("e1", milliseconds: 1000))
        await run.outbox.flush()
        #expect(run.outbox.changes.isEmpty)
        #expect(rainy.requests.isEmpty)
        await run.end()
        #expect(await kept().isEmpty)
    }
}
