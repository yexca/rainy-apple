import CryptoKit
import Foundation
import LoopbackServer
import Observation
import RainyAPI
import Synchronization
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyStore

/// Getting the files, and what the listener does with them.
@Suite(.ownDirectory)
@MainActor
struct DownloadsTests {
    private let rainy: FakeRainy
    private let album = Album(id: "a1")
    private static let size = FakeRainy.fileSize

    init() async throws {
        rainy = try await FakeRainy()
        rainy.change { $0.albums = [FakeRainy.album("a1", ["s1", "s2", "s3"])] }
    }

    private func started(_ time: ManualTime = ManualTime()) async throws -> DownloadRun {
        let run = try DownloadRun(rainy, time: time)
        try await run.start()
        return run
    }

    /// Whether the first bytes of these came. A request that is stopped before that does not go on, but starts over.
    private func isPartlyThere(_ ids: [Track.ID], _ run: DownloadRun) -> Bool {
        ids.allSatisfy { run.downloads.song($0)?.progress ?? 0 > 0.3 }
    }

    /// Answers every download with this.
    private func refuse(
        with status: Int, headers: [String: String] = [:], body: String = "", of ids: Set<Track.ID>? = nil
    ) {
        rainy.change {
            $0.intercept = { request, reply in
                let id = Track.ID(String(request.path.split(separator: "/").last ?? ""))
                guard request.path.hasPrefix("/api/download/"), ids?.contains(id) != false else { return false }
                try await reply.send(status, headers: headers, body: Data(body.utf8))
                return true
            }
        }
    }

    // MARK: Files

    @Test func anAlbumArrivesAsItIsOnTheServer() async throws {
        let run = try await started()
        #expect(run.downloads.canDownload)
        #expect(run.downloads.collections.isEmpty)
        run.downloads.download(album)
        #expect(run.downloads.collection(.album("a1"))?.state == .running)
        try await run.finish()

        let collection = try #require(run.downloads.collection(.album("a1")))
        #expect(collection.state == .finished)
        #expect(collection.album?.name == "Album a1")
        #expect((collection.songCount, collection.finishedCount) == (3, 3))
        #expect(run.downloads.tracks(of: .album("a1")).map(\.title) == ["Song s1", "Song s2", "Song s3"])
        #expect(run.downloads.byteCount == 3 * Self.size)
        for id in ["s1", "s2", "s3"] as [Track.ID] {
            #expect(run.state(id) == .finished)
            #expect(run.downloads.file(of: id)?.pathExtension == "wav")
            let content = try #require(run.content(id))
            #expect(SHA256.hash(data: content) == SHA256.hash(data: FakeRainy.file(of: id)))
        }
        #expect(run.fileNames.count == 3)
        await run.end()

        // Everything is known the next time, and none of it is loaded again.
        let count = rainy.server.requests.count { $0.path.hasPrefix("/api/download/") }
        let next = try await started()
        #expect(next.downloads.byteCount == 3 * Self.size)
        #expect(next.downloads.collection(.album("a1"))?.state == .finished)
        try await next.finish()
        #expect(rainy.server.requests.count { $0.path.hasPrefix("/api/download/") } == count)
        await next.end()
    }

    @Test func twoComeAtATimeInOrder() async throws {
        let open = rainy.hold(["s1", "s2", "s3"])
        let run = try await started()
        run.downloads.download(album)
        try await until { run.downloads.running.count == 2 && rainy.count("GET /api/download/s2") == 1 }
        #expect(run.downloads.running.map(\.id) == ["s1", "s2"])
        #expect(run.downloads.waitingCount == 1)
        #expect(run.state("s1") == .running)
        #expect(run.state("s3") == .waiting)
        try await until { isPartlyThere(["s1"], run) }
        #expect(rainy.count("GET /api/download/s3") == 0)
        open.finish()
        try await run.finish()
        #expect(run.downloads.running.isEmpty)
        await run.end()
    }

    // MARK: Going on

    @Test func aDownloadThatBreaksOffGoesOnAfterAPause() async throws {
        rainy.change { $0.music.cuts = ["s1": [10_000, 5000]] }
        let run = try await started()
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await until { run.isPausing }
        #expect(run.state("s1") == .waiting)
        #expect(run.downloads.song("s1").map { $0.progress > 0.3 && $0.progress < 0.4 } == true)
        run.time.pass(2)
        try await until { rainy.ranges(of: "s1").count == 2 && run.isPausing }
        // It got on, so this is no second failure.
        #expect(run.time.pauses.suffix(2) == [.seconds(2), .seconds(2)])
        run.time.pass(2)
        try await run.finish()
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-", "bytes=15000-"])
        #expect(run.content("s1") == FakeRainy.file(of: "s1"))
        await run.end()
    }

    /// The listener closes the app, or signs in again. Nobody waits for the file.
    @Test func theNextRunGoesOnWhereTheAppEnded() async throws {
        let open = rainy.hold(["s1"])
        defer { open.finish() }
        let first = try await started()
        first.downloads.download(album)
        try await until { first.state("s3") == .finished && isPartlyThere(["s1"], first) }
        await first.end()
        #expect(first.fileNames.count { $0.hasSuffix(".part") } == 1)

        let second = try DownloadRun(rainy, time: first.time)
        await second.downloads.open()
        try await until { second.downloads.isReady }
        #expect(second.downloads.song("s1").map { $0.progress > 0.3 } == true, "Also before the server answers")
        try await second.finish()
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-"])
        #expect(rainy.ranges(of: "s2") == [""])
        #expect(second.content("s1") == FakeRainy.file(of: "s1"))
        #expect(second.fileNames.count == 3)
        await second.end()
    }

    /// The whole file was there, and the app ended before it got its name.
    @Test func aFileThatIsAllThereIsOnlyFinished() async throws {
        let first = try await started()
        var download = Download(FakeRainy.album("a1", ["s1"]).tracks[0])
        (download.etag, download.totalByteCount) = ("\"32044-1\"", Self.size)
        let store = await first.store.value
        try FakeRainy.file(of: "s1").write(to: store.file(of: download))
        var edit = DownloadEdit()
        edit.collections = [SavedCollection(Collection(.track, "s1"))]
        edit.members = [Collection(.track, "s1"): ["s1"]]
        edit.downloads = [download]
        try await store.apply(edit)
        await first.end()

        let second = try await started()
        try await until { second.state("s1") == .finished }
        #expect(rainy.ranges(of: "s1") == [])
        #expect(second.content("s1") == FakeRainy.file(of: "s1"))
        await second.end()
    }

    @Test func aFileThatChangedInTheMeantimeStartsOver() async throws {
        rainy.change { $0.music.cuts = ["s1": [10_000]] }
        let first = try await started()
        first.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await until { first.isPausing }
        await first.end()

        let new = FakeRainy.file(of: "another")
        rainy.change {
            $0.music.files = ["s1": new]
            $0.music.versions = ["s1": 2]
        }
        let second = try await started()
        try await second.finish()
        #expect(second.content("s1") == new)
        await second.end()
    }

    // MARK: What the server answers

    @Test func onePieceOfBadLuckDoesNotStopTheOthers() async throws {
        refuse(with: 500, of: ["s1"])
        let run = try await started()
        run.downloads.download(album)
        try await until { run.state("s2") == .finished }
        // Whoever fails twice waits until the others are here.
        try await run.tryAgain { run.state("s3") == .finished }
        #expect(run.state("s1") != .finished)
        #expect(run.downloads.collection(.album("a1"))?.state == .running)
        rainy.change { $0.intercept = nil }
        try await run.tryAgain { run.state("s1") == .finished }
        await run.end()
    }

    @Test(arguments: [
        (500, [:]), (503, [:]), (429, [:]), (302, ["Location": "http://127.0.0.1:1/"]),
        (200, ["Content-Type": "text/html"]),
    ] as [(Int, [String: String])])
    func withoutAProperAnswerItIsTriedLessAndLessOften(status: Int, headers: [String: String]) async throws {
        let run = try await started()
        refuse(with: status, headers: headers, body: "<!DOCTYPE html>")
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        for (number, pause) in [2, 8, 30, 120, 300, 300].enumerated() {
            try await until { run.time.pauses.count == number + 1 && run.isPausing }
            #expect(run.time.pauses.last == .seconds(pause))
            #expect(run.state("s1") == .waiting)
            run.time.pass(TimeInterval(pause))
        }
        try await until { run.time.pauses.count == 7 }
        rainy.change { $0.intercept = nil }
        // The network changed.
        run.downloads.wake()
        try await run.finish()
        await run.end()
    }

    @Test func aServerThatIsBackIsAskedAtOnce() async throws {
        let run = try await started()
        rainy.server.isOffline = true
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await until { run.isPausing }
        rainy.server.isOffline = false
        run.downloads.serverAnswered()
        try await run.finish()
        #expect(run.state("s1") == .finished)
        await run.end()
    }

    /// The next session has another token, and goes on with what is there.
    @Test func whenTheSessionIsOverEverythingWaits() async throws {
        rainy.change { $0.music.cuts = ["s1": [10_000]] }
        let first = try await started()
        first.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await until { first.isPausing }
        rainy.change { $0.knowsSession = false }
        first.time.pass(2)
        try await until { first.downloads.pause == .signedOut }
        #expect(first.isSignedOut)
        try await until { first.downloads.running.isEmpty }
        let count = rainy.requests.count
        first.downloads.wake()
        first.downloads.libraryChanged()
        first.time.pass(3600)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rainy.requests.count == count)
        #expect(first.state("s1") == .waiting)
        await first.end()

        rainy.change { $0.knowsSession = true }
        let second = try DownloadRun(rainy, token: "test-another")
        try await second.start()
        try await second.finish()
        #expect(rainy.ranges(of: "s1").last == "bytes=10000-")
        #expect(rainy.server.requests.last { $0.path == "/api/download/s1" }?.headers["authorization"]
            == "Bearer test-another")
        #expect(second.content("s1") == FakeRainy.file(of: "s1"))
        await second.end()
    }

    @Test func withoutPermissionEverythingStopsAndStays() async throws {
        let run = try await started()
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await run.finish()
        rainy.change { $0.music.mayDownload = false }
        run.downloads.download(album)
        try await until { run.downloads.pause == .notAllowed && run.downloads.running.isEmpty }
        #expect(!run.downloads.canDownload)
        #expect(run.content("s1") != nil)
        #expect(run.state("s2") == .waiting)
        await run.end()

        // It is remembered for a start without the server.
        rainy.server.isOffline = true
        let next = try DownloadRun(rainy, time: run.time)
        await next.downloads.open()
        try await until { next.downloads.isReady }
        #expect(!next.downloads.canDownload)
        #expect(next.downloads.pause == .notAllowed)
        #expect(next.content("s1") != nil)
        try await until { !next.time.pauses.isEmpty && next.downloads.isIdle }

        rainy.server.isOffline = false
        rainy.change { $0.music.mayDownload = true }
        next.downloads.wake()
        try await next.finish()
        #expect(next.downloads.canDownload)
        #expect(next.downloads.byteCount == 3 * Self.size)
        await next.end()
    }

    /// The account may download, and still does not get this one. That is no reason to stop, nor to ask forever.
    @Test func aSongThatIsRefusedAloneFailsAlone() async throws {
        refuse(with: 403, body: #"{"error":{"code":"forbidden","message":""}}"#, of: ["s2"])
        let run = try await started()
        run.downloads.download(album)
        try await run.tryAgain { run.state("s2") == .failed(.refused) }
        try await run.finish()
        #expect(rainy.ranges(of: "s2").count == 2)
        #expect(run.state("s3") == .finished)
        #expect(run.downloads.collection(.album("a1"))?.failures == [.refused: 1])
        #expect(run.downloads.collection(.album("a1"))?.state == .finished)
        await run.end()
    }

    @Test func aMissingFileIsTriedAgainWhenTheLibraryChanged() async throws {
        let run = try await started()
        rainy.change { ($0.missing, $0.gone) = (["s1"], ["s2"]) }
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        run.downloads.download(FakeRainy.album("a1", ["s2"]).tracks[0])
        try await run.finish()
        #expect(run.state("s1") == .failed(.missing))
        #expect(run.state("s2") == .failed(.gone))

        rainy.change { ($0.missing, $0.gone) = ([], []) }
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await until { run.state("s1") == .finished && run.state("s2") == .finished }
        await run.end()
    }

    @Test func whatIsNoMusicIsNotTaken() async throws {
        let page = Data("<!DOCTYPE html><title>Rain</title>".utf8)
        rainy.change { $0.music.files = ["s1": page] }
        let run = try await started()
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await run.finish()
        #expect(run.state("s1") == .failed(.unrecognized))
        #expect(run.downloads.file(of: "s1") == nil)
        #expect(run.fileNames.isEmpty)

        rainy.change { $0.music.files = [:] }
        run.downloads.retry()
        try await run.finish()
        #expect(run.state("s1") == .finished)
        await run.end()
    }

    /// The system does not decode some formats, and what a server converts has no length to check.
    @Test func whatTheDeviceCannotPlayIsNotLoaded() async throws {
        let run = try DownloadRun(rainy) { $0.id != "s2" }
        try await run.start()
        run.downloads.download(album)
        try await run.finish()
        #expect(run.state("s2") == .failed(.unsupported))
        #expect(rainy.ranges(of: "s2").isEmpty)
        run.downloads.retry()
        try await run.finish()
        #expect(rainy.ranges(of: "s2").isEmpty)
        await run.end()

        // A later system may.
        let next = try await started()
        try await until { next.state("s2") == .finished }
        await next.end()
    }

    // MARK: The device

    @Test func oneGigabyteStaysFree() async throws {
        let run = try await started()
        run.freeByteCount = 1_000_000_000 + Self.size - 1
        run.downloads.download(album)
        try await until { run.downloads.pause == .noSpace && run.downloads.running.isEmpty }
        #expect(run.state("s3") == .waiting)
        let count = rainy.requests.count
        run.time.pass(3600)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rainy.requests.count == count, "Nobody asks again before there is room")
        run.freeByteCount = 5_000_000_000
        run.downloads.wake()
        try await run.finish()
        #expect(run.downloads.byteCount == 3 * Self.size)
        await run.end()
    }

    /// The library may have an old size. What counts is what the server says before the first byte.
    @Test func theSizeOfTheAnswerCounts() async throws {
        let big = FakeRainy.file(of: "s1") + Data(count: 100_000)
        rainy.change { $0.music.files = ["s1": big] }
        let run = try await started()
        run.freeByteCount = 1_000_000_000 + Self.size
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await until { run.downloads.pause == .noSpace && run.downloads.running.isEmpty }
        #expect(rainy.ranges(of: "s1") == [""])
        let files = run.fileNames.map { TestDirectory.url.appending(path: "downloads/\($0)") }
        #expect(try files.allSatisfy { try Data(contentsOf: $0).isEmpty })
        await run.end()
    }

    /// With a full disk, the database takes nothing either.
    @Test func whatTheDatabaseDoesNotTakeIsDoneLater() async throws {
        let run = try await started()
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await run.finish()
        let database = await run.store.value.database
        try await database.write {
            try $0.execute(sql: """
                CREATE TRIGGER full BEFORE UPDATE ON download BEGIN SELECT RAISE(ABORT, 'full'); END
                """)
        }
        run.downloads.download(FakeRainy.album("a1", ["s2"]).tracks[0])
        try await until { run.downloads.pause == .noStorage && run.downloads.running.isEmpty }
        #expect(run.state("s2") == .waiting)
        #expect(run.downloads.file(of: "s2") == nil)
        #expect(run.downloads.byteCount == Self.size)
        #expect(run.content("s1") != nil)

        try await database.write { try $0.execute(sql: "DROP TRIGGER full") }
        run.downloads.wake()
        try await run.finish()
        #expect(run.content("s2") == FakeRainy.file(of: "s2"))
        await run.end()
    }

    @Test(arguments: [DownloadPause.needsWiFi, .lowDataMode])
    func aNetworkThatIsNotAllowedStopsUntilThereIsAnother(pause: DownloadPause) async throws {
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        let run = try await started()
        run.downloads.download(album)
        try await until { isPartlyThere(["s1", "s2"], run) }
        run.downloads.hold(pause)
        try await until { run.downloads.running.isEmpty }
        #expect(run.downloads.pause == pause)
        run.downloads.wake()
        try await run.finish()
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-"])
        await run.end()
    }

    @Test func aNewRuleForNetworksCountsAtOnce() async throws {
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        let run = try await started()
        #expect(!run.downloads.usesCellular)
        run.downloads.hold(.needsWiFi)
        run.downloads.download(album)
        run.downloads.hold(.needsWiFi)
        run.downloads.usesCellular = true
        try await until { isPartlyThere(["s1", "s2"], run) }
        run.downloads.usesCellular = false
        try await run.finish()
        #expect(rainy.ranges(of: "s1") == ["", "bytes=10000-"], "The request that ran had the old rule")
        await run.end()
    }

    // MARK: Who may download

    @Test func theDemoDownloadsNothing() async throws {
        let run = try DownloadRun(rainy, token: nil)
        await run.downloads.open()
        try await until { run.downloads.pause == .notAllowed }
        #expect(!run.downloads.canDownload)
        run.downloads.download(album)
        run.downloads.downloadFavorites()
        #expect(run.downloads.collections.isEmpty)
        #expect(rainy.requests.isEmpty)
        await run.end()
    }

    @Test func anAccountWithoutPermissionDownloadsNothing() async throws {
        rainy.change { $0.music.mayDownload = false }
        let run = try await started()
        #expect(!run.downloads.canDownload)
        #expect(run.downloads.pause == .notAllowed)
        run.downloads.download(album)
        #expect(run.downloads.collections.isEmpty)
        #expect(run.downloads.song("s1") == nil)
        #expect(rainy.requests == ["GET /api/auth/status"])
        await run.end()
    }

    /// Another copy of the app has the database.
    @Test func withoutTheDatabaseNothingIsDownloaded() async throws {
        let owner = await AccountStore.open(in: TestDirectory.url)
        let run = try DownloadRun(rainy)
        await run.downloads.open()
        try await until { run.downloads.pause == .noStorage }
        #expect(!run.downloads.canDownload)
        run.downloads.wake()
        run.downloads.download(album)
        #expect(run.downloads.pause == .noStorage)
        #expect(run.downloads.collections.isEmpty)
        await run.end()
        await owner.close()
    }

    // MARK: Removing and stopping

    @Test func aSongStaysAsLongAsSomethingHasIt() async throws {
        rainy.change { $0.playlists = [.init(id: "p1", name: "Rain", trackIds: ["s2", "t1"])] }
        let run = try await started()
        run.downloads.download(album)
        run.downloads.download(Playlist(id: "p1"))
        try await run.finish()
        #expect(run.fileNames.count == 4)
        run.downloads.remove(.album("a1"))
        #expect(run.downloads.song("s1") == nil)
        #expect(run.state("s2") == .finished)
        #expect(run.downloads.byteCount == 2 * Self.size)
        #expect(run.downloads.collections.map(\.target) == [.playlist("p1")])
        await run.end()

        let next = try await started()
        #expect(next.fileNames.count == 2)
        #expect(next.content("s2") == FakeRainy.file(of: "s2"))
        next.downloads.remove(.playlist("p1"))
        #expect(next.downloads.byteCount == 0)
        await next.end()
        #expect(next.fileNames.isEmpty)
    }

    @Test func removingEndsADownloadThatRuns() async throws {
        let open = rainy.hold(["s1", "s2"])
        defer { open.finish() }
        let run = try await started()
        run.downloads.download(album)
        try await until { isPartlyThere(["s1"], run) }
        run.downloads.remove(.album("a1"))
        #expect(run.downloads.song("s1") == nil)
        // At once again: the old transfer must not touch the new one.
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        rainy.change { $0.intercept = nil }
        try await run.finish()
        #expect(run.content("s1") == FakeRainy.file(of: "s1"))
        #expect(rainy.ranges(of: "s1") == ["", ""])
        #expect(run.fileNames.count == 1)
        await run.end()
    }

    @Test func oneSongOfAnAlbumCanGo() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        run.downloads.remove(.song("s2"))
        #expect(run.state("s2") == .failed(.removed))
        let collection = try #require(run.downloads.collection(.album("a1")))
        #expect((collection.songCount, collection.finishedCount) == (2, 2))
        #expect(collection.state == .finished)
        #expect(collection.failures.isEmpty)

        // Nothing brings it back but the listener.
        run.time.pass(900)
        run.downloads.libraryChanged()
        run.downloads.retry()
        run.downloads.download(album)
        try await run.finish()
        #expect(run.state("s2") == .failed(.removed))
        #expect(run.fileNames.count == 2)
        #expect(rainy.ranges(of: "s2") == [""])
        run.downloads.download(FakeRainy.album("a1", ["s2"]).tracks[0])
        try await run.finish()
        #expect(run.state("s2") == .finished)
        #expect((collection.songCount, collection.finishedCount) == (3, 3))
        await run.end()
    }

    @Test func aSongThatIsRemovedWhileItComesStaysAway() async throws {
        let open = rainy.hold(["s1"])
        defer { open.finish() }
        let run = try await started()
        run.downloads.download(album)
        try await until { isPartlyThere(["s1"], run) }
        run.downloads.remove(.song("s1"))
        try await run.finish()
        #expect(run.state("s1") == .failed(.removed))
        #expect(run.fileNames.count == 2)
        await run.end()
    }

    @Test func aStoppedAlbumKeepsWhatIsThere() async throws {
        let open = rainy.hold(["s2", "s3"])
        defer { open.finish() }
        let run = try await started()
        run.downloads.download(album)
        try await until { run.state("s1") == .finished && isPartlyThere(["s2", "s3"], run) }
        run.downloads.stop(.album("a1"))
        try await until { run.downloads.running.isEmpty }
        #expect(run.downloads.collection(.album("a1"))?.state == .stopped)
        #expect(run.downloads.waitingCount == 0)
        #expect(run.downloads.song("s1")?.isStopped == false)
        #expect(run.downloads.song("s2")?.isStopped == true)
        await run.end()

        let next = try await started()
        try await next.finish()
        #expect(next.downloads.collection(.album("a1"))?.state == .stopped)
        #expect(next.state("s2") == .waiting)
        #expect(next.downloads.song("s2")?.isStopped == true)
        #expect(next.content("s1") != nil)
        next.downloads.download(album)
        try await next.finish()
        #expect(next.downloads.collection(.album("a1"))?.state == .finished)
        #expect(rainy.ranges(of: "s2") == ["", "bytes=10000-"])
        await next.end()
    }

    @Test func removingEverythingLeavesNothing() async throws {
        rainy.change { $0.stars = ["track/t1"] }
        let run = try await started()
        run.downloads.download(album)
        run.downloads.downloadFavorites()
        run.downloads.download(FakeRainy.tracks[2])
        try await run.finish()
        #expect(run.fileNames.count == 5)
        run.downloads.removeAll()
        #expect(run.downloads.collections.isEmpty)
        #expect((run.downloads.finishedCount, run.downloads.byteCount) == (0, 0))
        #expect(run.downloads.song("s1") == nil)
        await run.end()
        #expect(run.fileNames.isEmpty)
        let next = try await started()
        #expect(next.downloads.collections.isEmpty)
        await next.end()
    }

    // MARK: Files that do not play

    @Test func aBrokenFileIsReplacedOnceUnderAnotherName() async throws {
        let run = try await started()
        let track = FakeRainy.album("a1", ["s1"]).tracks[0]
        run.downloads.download(track)
        try await run.finish()
        let first = try #require(run.downloads.file(of: "s1"))
        try Data("noise".utf8).write(to: first)
        run.downloads.replace(first, of: "s1")
        run.downloads.replace(first, of: "s1")
        #expect(run.state("s1") != .finished)
        try await run.finish()
        let second = try #require(run.downloads.file(of: "s1"))
        #expect(second != first)
        #expect(run.content("s1") == FakeRainy.file(of: "s1"))
        #expect(run.fileNames.count == 1)

        // The server's own file does not play either.
        run.downloads.replace(second, of: "s1")
        #expect(run.state("s1") == .failed(.unplayable))
        await run.end()
        #expect(run.fileNames.isEmpty)
    }

    /// Something else may have been wrong. As long as there is no other file, it may still play after the next start.
    @Test func aFileThatLooksWholeStaysUntilTheNextIsThere() async throws {
        let run = try await started()
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await run.finish()
        let file = try #require(run.downloads.file(of: "s1"))
        rainy.server.isOffline = true
        run.downloads.replace(file, of: "s1")
        try await until { run.isPausing }
        #expect(run.downloads.file(of: "s1") == file)
        rainy.server.isOffline = false
        run.downloads.wake()
        try await run.finish()
        #expect(run.downloads.file(of: "s1") != file)
        #expect(run.fileNames.count == 1)
        await run.end()
    }

    // MARK: What screens see

    /// What was finished long ago says nothing about what is on its way now.
    @Test func theProgressIsAboutWhatIsOnItsWay() async throws {
        rainy.change { $0.albums.append(FakeRainy.album("a2", ["n1", "n2", "n3"])) }
        let run = try await started()
        #expect(run.downloads.progress == nil)
        run.downloads.download(album)
        try await run.finish()
        #expect(run.downloads.progress == nil)
        #expect(run.downloads.progress(of: .album("a1")) == 1)
        #expect((run.downloads.finishedCount, run.downloads.byteCount) == (3, 3 * Self.size))
        #expect(run.downloads.finishedTracks.map(\.id) == ["s1", "s2", "s3"])

        let open = rainy.hold(["n2", "n3"])
        defer { open.finish() }
        run.downloads.download(Album(id: "a2"))
        #expect(run.downloads.progress(of: .album("a2")) == 0)
        try await until { run.state("n1") == .finished && isPartlyThere(["n2", "n3"], run) }
        let part = 10_000 / Double(Self.size)
        #expect(try abs(#require(run.downloads.progress) - (1 + 2 * part) / 3) < 0.001)
        #expect(abs(run.downloads.progress(of: .album("a2")) - (1 + 2 * part) / 3) < 0.001)
        #expect(run.downloads.progress(of: .album("a1")) == 1)
        #expect(run.downloads.finishedCount == 4)

        run.downloads.stop(.album("a2"))
        try await until { run.downloads.running.isEmpty }
        #expect(run.downloads.progress == nil)
        #expect(abs(run.downloads.progress(of: .album("a2")) - (1 + 2 * part) / 3) < 0.001, "What came stays")
        await run.end()
        let next = try await started()
        #expect(abs(next.downloads.progress(of: .album("a2")) - (1 + 2 * part) / 3) < 0.001)
        next.downloads.download(Album(id: "a2"))
        #expect(try abs(#require(next.downloads.progress) - part) < 0.001, "Before anything new came")
        open.finish()
        try await next.finish()
        #expect(next.downloads.progress == nil)
        next.downloads.remove(.song("n1"))
        #expect((next.downloads.finishedCount, next.downloads.byteCount) == (5, 5 * Self.size))
        await next.end()
    }

    @Test func onlyTheSongsOfOneCollectionAreTriedAgain() async throws {
        rainy.change {
            $0.playlists = [
                .init(id: "p1", name: "Rain", trackIds: ["s1", "s2"]), .init(id: "p2", name: "Snow", trackIds: ["n1"]),
            ]
            $0.albums.append(FakeRainy.album("a2", ["n1"]))
            $0.music.files = ["s1": Data("noise".utf8), "n1": Data("noise".utf8)]
        }
        let run = try await started()
        run.downloads.download(Playlist(id: "p1"))
        run.downloads.download(Playlist(id: "p2"))
        try await run.finish()
        #expect(run.state("s1") == .failed(.unrecognized))
        #expect(run.downloads.progress(of: .playlist("p1")) == 1, "What cannot be had is not waited for")
        rainy.change { $0.music.files = [:] }
        run.downloads.retry(.playlist("p1"))
        try await run.finish()
        #expect(run.state("s1") == .finished)
        #expect(run.state("n1") == .failed(.unrecognized))
        await run.end()
    }

    @Test func progressIsOnlyNewsForItsOwnSong() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        run.downloads.remove(.song("s1"))
        let open = rainy.hold(["s1"])
        run.downloads.download(FakeRainy.album("a1", ["s1"]).tracks[0])
        try await until { isPartlyThere(["s1"], run) }

        let downloads = run.downloads
        let other = Reader { _ = (downloads.song("s2")?.state, downloads.song("s2")?.progress) }
        let list = Reader { _ = (downloads.collections.map(\.state), downloads.byteCount, downloads.waitingCount) }
        let own = Reader { _ = downloads.song("s1")?.progress }
        for count in stride(from: Int64(11_000), to: 30_000, by: 1000) {
            downloads.song("s1")?.show(count)
            await Task.yield()
        }
        try await until { own.count > 5 }
        #expect(other.count == 0)
        #expect(list.count == 0)
        open.finish()
        try await run.finish()
        #expect(other.count == 0)
        await run.end()
    }
}

/// Reads values as a screen does, and counts how often it is told that they are different.
@MainActor
private final class Reader {
    private(set) var count = 0
    private let read: () -> Void

    init(_ read: @escaping () -> Void) {
        self.read = read
        observe()
    }

    private func observe() {
        withObservationTracking(read) { [weak self] in
            Task { @MainActor in
                self?.count += 1
                self?.observe()
            }
        }
    }
}
