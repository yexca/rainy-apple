import Foundation
import RainyAPI
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyPlayer

/// What becomes of the downloads when the system does not let the app go on in the background.
@Suite(.ownDirectory)
@MainActor
struct DownloadRestTests {
    private let rainy: FakeRainy
    private let album = Album(id: "a1")

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change { $0.albums = [FakeRainy.album("a1", ["s1", "s2", "s3"])] }
    }

    private func started() async throws -> DownloadRun {
        let run = try DownloadRun(rainy)
        try await run.start()
        return run
    }

    /// Two songs whose first bytes are here, and one that waits.
    private func resting() async throws -> (DownloadRun, AsyncStream<Never>.Continuation) {
        let open = rainy.hold(["s1", "s2"])
        let run = try await started()
        run.downloads.download(album)
        try await until { ["s1", "s2"].allSatisfy { run.downloads.song($0)?.progress ?? 0 > 0.3 } }
        await run.downloads.rest()
        return (run, open)
    }

    private func comeBack(_ run: DownloadRun) {
        run.downloads.endRest()
        run.downloads.wake()
    }

    /// The app may still play music, so it hears of the network and the server.
    @Test func nothingBeginsUntilTheListenerIsBack() async throws {
        let (run, open) = try await resting()
        defer { open.finish() }
        #expect(run.downloads.running.isEmpty, "Everything has stopped when this returns")
        #expect(run.downloads.waitingCount == 3)
        #expect(run.downloads.pause == nil)
        let count = rainy.requests.count
        run.downloads.wake()
        run.downloads.serverAnswered()
        run.time.pass(3600)
        run.downloads.libraryChanged()
        run.downloads.favoritesChanged()
        try await Task.sleep(for: .milliseconds(50))
        #expect(rainy.requests.count == count)
        #expect(run.downloads.running.isEmpty)

        comeBack(run)
        try await run.finish()
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-"])
        #expect(rainy.ranges(of: "s2") == ["", "bytes=10000-"])
        #expect(run.content("s1") == FakeRainy.file(of: "s1"))
        await run.end()
    }

    @Test func anotherDownloadOfTheListenerEndsIt() async throws {
        let (run, open) = try await resting()
        defer { open.finish() }
        run.downloads.download(FakeRainy.tracks[0])
        try await run.finish()
        #expect(run.downloads.finishedCount == 4)
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-"])
        await run.end()
    }

    /// It is about the app that runs. The next one begins in front.
    @Test func itEndsWithTheApp() async throws {
        let (run, open) = try await resting()
        defer { open.finish() }
        await run.end()
        let next = try await started()
        #expect(next.downloads.collection(.album("a1"))?.state != .stopped)
        try await next.finish()
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-"])
        await next.end()
    }

    /// Whatever was on its way when the app had to stop, everything arrives when the listener is back, also when they
    /// are back before it has stopped.
    @Test(arguments: 1...40 as ClosedRange<UInt64>)
    func nothingIsForgottenWhenTheListenerIsBack(seed: UInt64) async throws {
        let ids = (1...3).map { Track.ID("s\($0)") }
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ids) { ($0.hasLyrics, $0.coverArt) = (true, "c-\($0.id)") }]
            $0.music.lyrics = Dictionary(uniqueKeysWithValues: ids.map { ($0, "Rain") })
            $0.music.pictures = Dictionary(uniqueKeysWithValues: ids.map { ("c-\($0)", Data("picture".utf8)) })
        }
        var random = SeededGenerator(state: seed)
        let run = try await started()
        run.downloads.download(album)
        for _ in 1...3 {
            // Somewhere between the page of the album and the last lyrics.
            let count = rainy.requests.count + Int.random(in: 0...4, using: &random)
            try await until { rainy.requests.count >= count || run.downloads.isDone }
            let isBackAtOnce = Bool.random(using: &random)
            let resting = Task { await run.downloads.rest() }
            if isBackAtOnce { await Task.yield() } else { await resting.value }
            comeBack(run)
            await resting.value
        }
        try await run.finish()
        #expect(run.downloads.collection(.album("a1"))?.finishedCount == ids.count)
        #expect(run.downloads.withoutDetails.isEmpty)
        for id in ids { #expect(run.content(id) == FakeRainy.file(of: id)) }
        await run.end()
    }

    // MARK: Whether there is something to do

    /// The app must not stop before the server told which songs there are, nor before the lyrics are here.
    @Test func thereIsSomethingToDoFromTheFirstQuestionToTheLastAnswer() async throws {
        let (page, openPage) = AsyncStream<Never>.makeStream()
        let (lyrics, openLyrics) = AsyncStream<Never>.makeStream()
        rainy.change {
            $0.albums = [FakeRainy.album("a1", ["s1"]) { $0.hasLyrics = true }]
            $0.music.lyrics = ["s1": "Rain"]
            $0.intercept = { request, _ in
                switch request.path {
                case "/api/albums/a1": for await _ in page {}
                case "/api/lyrics/s1": for await _ in lyrics {}
                default: break
                }
                return false
            }
        }
        let run = try await started()
        #expect(!run.downloads.isUnderWay)
        run.downloads.download(album)
        try await until { rainy.count("GET /api/albums/a1") == 1 }
        #expect(run.downloads.isUnderWay)
        #expect(run.downloads.tally == nil)

        openPage.finish()
        try await until { rainy.count("GET /api/lyrics/s1") == 1 }
        #expect(run.state("s1") == .finished)
        #expect(run.downloads.isUnderWay)
        #expect(run.downloads.tally == nil)

        openLyrics.finish()
        try await run.finish()
        #expect(!run.downloads.isUnderWay)
        await run.end()
    }

    @Test func theTallyCountsSongs() async throws {
        let open = rainy.hold(["s2", "s3"])
        let run = try await started()
        run.downloads.download(album)
        try await until {
            run.state("s1") == .finished && run.downloads.song("s3")?.progress ?? 0 > 0.3
                && run.downloads.song("s2")?.progress ?? 0 > 0.3
        }
        let tally = try #require(run.downloads.tally)
        #expect((tally.songCount, tally.endedCount) == (3, 1))
        #expect(abs(tally.done - (1 + 20_000 / Double(FakeRainy.fileSize))) < 0.001)
        #expect(run.downloads.progress == tally.progress)
        open.finish()
        try await run.finish()
        await run.end()
    }
}
