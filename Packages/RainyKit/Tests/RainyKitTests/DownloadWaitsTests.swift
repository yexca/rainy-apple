import Foundation
import RainyAPI
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyPlayer

/// Songs that wait are never forgotten: something always goes on with them.
@Suite(.ownDirectory)
@MainActor
struct DownloadWaitsTests {
    private let rainy: FakeRainy

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ["s1", "s2"]) { $0.hasLyrics = $0.id == "s1" }]
            $0.music.lyrics = ["s1": "Rain"]
        }
    }

    private func started() async throws -> DownloadRun {
        let run = try DownloadRun(rainy)
        try await run.start()
        return run
    }

    private func song(_ id: Track.ID) -> Track { rainy.now.track(id)! }

    /// What happens to a file at first.
    enum Trouble: Sendable { case refusal, silence }

    /// Holds back the answer to a small request, while the server has a problem with the file of `s2`.
    private func trouble(_ trouble: Trouble, holding path: String) -> AsyncStream<Never>.Continuation {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, reply in
                if request.path == path { for await _ in gate {} }
                guard request.path == "/api/download/s2" else { return false }
                switch trouble {
                case .refusal: try await reply.send(500)
                case .silence: reply.cut()
                }
                return true
            }
        }
        return open
    }

    /// Waits for the second try of `s2` while the answer to a small request is still on its way.
    private func waiting(_ trouble: Trouble, for path: String) async throws -> (DownloadRun, () -> Void) {
        let run = try await started()
        let open = self.trouble(trouble, holding: path)
        let count = rainy.count("GET \(path)")
        if path == "/api/auth/status" {
            run.time.pass(900)
            run.downloads.libraryChanged()
        } else {
            run.downloads.download(song("s1"))
        }
        try await until("the small request") { rainy.count("GET \(path)") > count }
        run.downloads.download(song("s2"))
        try await until("the wait") { run.isPausing }
        return (run, { open.finish() })
    }

    /// The server had a problem with this file. That it answers something else is no reason to ask for it again.
    @Test(arguments: ["/api/lyrics/s1", "/api/auth/status"])
    func aSmallAnswerDoesNotShortenTheWaitForAFile(_ path: String) async throws {
        let (run, answer) = try await waiting(.refusal, for: path)
        answer()
        try await until { run.downloads.isIdle }
        #expect(run.isPausing, "Somebody still waits, and says so")
        try await Task.sleep(for: .milliseconds(50))
        #expect(rainy.count("GET /api/download/s2") == 1)
        #expect(run.time.pauses.suffix(1) == [.seconds(2)])

        // Nor does it start the pauses over.
        run.time.pass(2)
        try await until { rainy.count("GET /api/download/s2") == 2 && run.isPausing }
        #expect(run.time.pauses.suffix(2) == [.seconds(2), .seconds(8)])
        rainy.change { $0.intercept = nil }
        run.time.pass(8)
        try await run.finish()
        #expect(run.state("s2") == .finished)
        await run.end()
    }

    /// Nobody answered, and now somebody does: the file may be there as well.
    @Test(arguments: ["/api/lyrics/s1", "/api/auth/status"])
    func anAnswerEndsTheWaitForAServerThatWasAway(_ path: String) async throws {
        let (run, answer) = try await waiting(.silence, for: path)
        let now = run.time.now
        // The request that is held back is not affected by this.
        rainy.change {
            let old = $0.intercept
            $0.intercept = { request, reply in
                if request.path == "/api/download/s2" { return false }
                return try await old?(request, reply) ?? false
            }
        }
        answer()
        try await run.finish()
        #expect(run.state("s2") == .finished)
        #expect(run.time.now == now)
        await run.end()
    }

    /// The server serves files again, so the others do not wait for the rest of a pause.
    @Test func aFileThatArrivesEndsTheWaitForTheOthers() async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        let isBroken = Mutex(true)
        rainy.change {
            $0.intercept = { request, reply in
                switch request.path {
                case "/api/download/s1": for await _ in gate {}
                case "/api/download/s2" where isBroken.withLock { $0 }:
                    try await reply.send(500)
                    return true
                default: break
                }
                return false
            }
        }
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await until { run.downloads.isWaiting && run.state("s1") == .running }
        isBroken.withLock { $0 = false }
        open.finish()
        try await run.finish()
        #expect(run.downloads.collection(.album("a1"))?.finishedCount == 2)
        #expect(run.time.pauses == [.seconds(2)])
        await run.end()
    }

    /// One song is refused, and the server has a problem with another at the same time.
    /// The server can read no file, and only finds out after it began to answer.
    @Test func filesThatBreakOffDoNotEndEachOthersWait() async throws {
        let (gate, open) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path.hasPrefix("/api/download/") else { return false }
                if request.path == "/api/download/s2" { for await _ in gate {} }
                let headers = ["Content-Disposition": "attachment", "ETag": "\"1\"", "Content-Type": "audio/wav"]
                try await reply.begin(headers: headers, length: 32_044)
                try await Task.sleep(for: .milliseconds(20))
                reply.cut()
                return true
            }
        }
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await until("the first one broke off") { run.downloads.running.map(\.id) == ["s2"] }
        try await until("the wait") { run.time.sleeperCount > 0 }
        open.finish()
        try await until("the second one broke off") { run.isPausing }
        #expect(run.downloads.song("s2")?.record.totalByteCount == 32_044, "Its answer began")
        try await Task.sleep(for: .milliseconds(50))
        #expect(rainy.ranges(of: "s1").count == 1)
        #expect(rainy.ranges(of: "s2").count == 1)
        #expect(run.time.pauses.last == .seconds(2))

        rainy.change { $0.intercept = nil }
        run.time.pass(2)
        try await run.finish()
        await run.end()
    }

    @Test func aRefusalCountsWhileAnotherSongWaits() async throws {
        rainy.change {
            $0.intercept = { request, reply in
                switch request.path {
                case "/api/download/s1": try await reply.send(500)
                case "/api/download/s2":
                    try await reply.send(403, json: #"{"error":{"code":"forbidden","message":""}}"#)
                default: return false
                }
                return true
            }
        }
        let run = try await started()
        run.downloads.download(Album(id: "a1"))
        try await run.tryAgain { run.state("s2") == .failed(.refused) }
        #expect(run.state("s1") != .finished)
        #expect(rainy.count("GET /api/download/s2") == 2)
        await run.end()
    }

    /// Whatever goes wrong with whatever request, everything arrives in the end.
    @Test(arguments: 1...60 as ClosedRange<UInt64>)
    func nothingIsForgottenWhateverGoesWrong(seed: UInt64) async throws {
        let ids = (1...3).map { Track.ID("s\($0)") }
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ids) { ($0.hasLyrics, $0.coverArt) = (true, "c-\($0.id)") }]
            $0.music.lyrics = Dictionary(uniqueKeysWithValues: ids.map { ($0, "Rain") })
            $0.music.pictures = Dictionary(uniqueKeysWithValues: ids.map { ("c-\($0)", Data("picture".utf8)) })
        }
        let run = try await started()
        let random = Mutex(SeededGenerator(state: seed))
        rainy.change {
            $0.intercept = { _, reply in
                switch random.withLock({ Int.random(in: 0..<8, using: &$0) }) {
                case 0: try await reply.send(500)
                case 1: try await reply.send(429)
                case 2: reply.cut()
                default: return false
                }
                return true
            }
        }
        run.downloads.download(Album(id: "a1"))
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await until("all songs") {
            #expect(!run.isForgotten)
            if run.time.sleeperCount > 0 { run.time.pass(300) }
            return run.isForgotten || run.downloads.isDone
        }
        #expect(run.downloads.collection(.album("a1"))?.finishedCount == ids.count)
        await run.end()
    }
}

extension DownloadRun {
    /// Songs wait, and nothing is going to happen.
    fileprivate var isForgotten: Bool {
        downloads.waitingCount > 0 && downloads.running.isEmpty && !downloads.isWaiting
            && (downloads.pause == nil || downloads.pause == .noAnswer)
    }
}
