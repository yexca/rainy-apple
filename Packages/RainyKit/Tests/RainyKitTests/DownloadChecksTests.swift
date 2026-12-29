import Foundation
import LoopbackServer
import RainyAPI
import RainyPlayer
import Testing
@testable import KitSupport
@testable import RainyKit
@testable import RainyModel
@testable import RainyStore

/// What is on the device keeps up with the server, and no file goes unless it is certain that nobody wants it.
@Suite(.ownDirectory)
@MainActor
struct DownloadChecksTests {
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

    /// Something in the library changed, and the last look was long enough ago.
    private func look(_ run: DownloadRun, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await run.finish(sourceLocation: sourceLocation)
    }

    private func ids(of target: DownloadTarget, _ run: DownloadRun) -> [Track.ID]? {
        run.downloads.collection(target)?.songs
    }

    // MARK: Albums

    @Test func anAlbumGetsNewSongsAndLosesThoseThatMoved() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change {
            $0.move("s2", to: "elsewhere")
            $0.albums[0].tracks.insert(FakeRainy.album("a1", ["s0"]).tracks[0], at: 0)
            $0.albums[0].album.name = "Better name"
            var moved = Track(id: "s2")
            moved.albumId = "elsewhere"
            $0.songs.append(moved)
        }
        try await look(run)
        #expect(ids(of: .album("a1"), run) == ["s0", "s1", "s3"])
        #expect(run.state("s0") == .finished)
        #expect(run.downloads.song("s2") == nil)
        #expect(run.downloads.collection(.album("a1"))?.album?.name == "Better name")
        #expect(run.fileNames.count == 3)
        await run.end()
    }

    /// A disk that is not there takes every file with it, and comes back.
    @Test func missingFilesTakeNothingFromTheDevice() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change { $0.missing = ["s1", "s2"] }
        try await look(run)
        #expect(ids(of: .album("a1"), run) == ["s1", "s2", "s3"])
        #expect(run.downloads.collection(.album("a1"))?.finishedCount == 3)
        #expect(run.fileNames.count == 3)
        #expect(run.downloads.song("s1")?.isGone == false)

        rainy.change { $0.missing = ["s1", "s2", "s3"] }
        try await look(run)
        #expect(run.downloads.collection(.album("a1"))?.finishedCount == 3)
        rainy.change { $0.missing = [] }
        try await look(run)
        #expect(rainy.ranges(of: "s1") == [""], "It is the same file")
        await run.end()
    }

    @Test func whatTheServerLostStaysAndSaysSo() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change { $0.gone = ["s2"] }
        try await look(run)
        #expect(ids(of: .album("a1"), run) == ["s1", "s2", "s3"])
        #expect(run.state("s2") == .finished)
        #expect(run.downloads.song("s2")?.isGone == true)
        #expect(run.content("s2") == FakeRainy.file(of: "s2"))
        #expect(run.downloads.song("s1")?.isGone == false)
        // It is known to be gone, so nobody asks for it one by one again.
        let count = rainy.count("GET /api/tracks/s2")
        await run.end()

        let next = try await started()
        try await next.finish()
        #expect(next.downloads.song("s2")?.isGone == true)
        #expect(rainy.count("GET /api/tracks/s2") == count)
        rainy.change { $0.gone = [] }
        try await look(next)
        #expect(next.downloads.song("s2")?.isGone == false)
        await next.end()
    }

    /// The id of an album is made from its name.
    @Test func anAlbumWithAnotherNameIsTheSame() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change {
            $0.albums = [
                FakeRainy.album("a2", ["s1", "s2", "s4"]), FakeRainy.album("a3", ["s3", "s5"]),
            ]
        }
        try await look(run)
        #expect(run.downloads.collection(.album("a1")) == nil)
        #expect(ids(of: .album("a2"), run) == ["s1", "s2", "s4"])
        #expect(run.downloads.collection(.album("a2"))?.album?.name == "Album a2")
        #expect(run.state("s4") == .finished, "It keeps up with the new one")
        #expect(run.state("s3") == .finished, "It is another album's now, and still here")
        #expect(ids(of: .song("s3"), run) == ["s3"])
        #expect(run.downloads.song("s5") == nil)
        for id in ["s1", "s2", "s3"] as [Track.ID] { #expect(rainy.ranges(of: id) == [""]) }
        await run.end()

        let next = try await started()
        #expect(next.downloads.collections.map(\.target) == [.song("s3"), .album("a2")])
        await next.end()
    }

    /// The other one does not follow the server while it is stopped, so nobody would get the songs again.
    @Test(arguments: [false, true])
    func twoAlbumsThatBecomeOneKeepTheirFiles(isOtherStopped: Bool) async throws {
        rainy.change { $0.albums.append(FakeRainy.album("a2", ["s4", "s5"])) }
        let run = try await started()
        run.downloads.download(album)
        run.downloads.download(Album(id: "a2"))
        try await run.finish()
        if isOtherStopped { run.downloads.stop(.album("a2")) }
        rainy.change { $0.albums = [FakeRainy.album("a2", ["s1", "s2", "s3", "s4", "s5"])] }
        try await look(run)
        #expect(run.downloads.collections.map(\.target) == [.album("a2")])
        #expect(Set(ids(of: .album("a2"), run) ?? []) == ["s1", "s2", "s3", "s4", "s5"])
        for id in ["s1", "s2", "s3", "s4", "s5"] as [Track.ID] {
            #expect(run.content(id) == FakeRainy.file(of: id))
            #expect(rainy.ranges(of: id) == [""], "It was here all the time")
        }
        await run.end()

        let next = try await started()
        #expect(next.downloads.finishedCount == 5)
        #expect(next.fileNames.count == 5)
        await next.end()
    }

    @Test func aSongThatMovesToAnotherDownloadKeepsItsFile() async throws {
        rainy.change { $0.albums.append(FakeRainy.album("a2", ["s4"])) }
        let run = try await started()
        run.downloads.download(album)
        run.downloads.download(Album(id: "a2"))
        try await run.finish()
        rainy.change { $0.move("s2", to: "a2") }
        try await look(run)
        #expect(ids(of: .album("a1"), run) == ["s1", "s3"])
        #expect(Set(ids(of: .album("a2"), run) ?? []) == ["s2", "s4"])
        #expect(rainy.ranges(of: "s2") == [""])
        await run.end()
    }

    /// The server fails with one page every time.
    @Test func aPageThatNeverComesHoldsUpNoOther() async throws {
        rainy.change { $0.albums.append(FakeRainy.album("a2", ["s4"])) }
        let run = try await started()
        run.downloads.download(album)
        run.downloads.download(Album(id: "a2"))
        try await run.finish()
        rainy.change {
            $0.albums[1] = FakeRainy.album("a2", ["s4", "s5"])
            $0.intercept = { request, reply in
                guard request.path == "/api/albums/a1" else { return false }
                try await reply.send(500)
                return true
            }
        }
        let count = rainy.count("GET /api/albums/a1")
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await run.tryAgain { run.state("s5") == .finished && run.downloads.isDone }
        #expect(rainy.count("GET /api/albums/a1") == count + 3)
        #expect(ids(of: .album("a1"), run) == ["s1", "s2", "s3"])

        rainy.change { $0.intercept = nil }
        try await run.tryAgain { !run.downloads.isWaiting }
        try await look(run)
        #expect(rainy.count("GET /api/albums/a1") == count + 4, "The next round tries again")
        await run.end()
    }

    /// Without it, nobody knows what to download.
    @Test func thePageOfANewDownloadIsNeverLeftOut() async throws {
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/albums/a1" else { return false }
                try await reply.send(500)
                return true
            }
        }
        let run = try await started()
        run.downloads.download(album)
        try await run.tryAgain { rainy.count("GET /api/albums/a1") >= 6 }
        #expect(run.downloads.isUnderWay)
        rainy.change { $0.intercept = nil }
        try await run.tryAgain { run.downloads.isDone }
        #expect(run.downloads.finishedCount == 3)
        await run.end()
    }

    /// A disk that is away is one thing to know, and not one for each song in every round.
    @Test func manyMissingFilesAreNotAskedForAgainAndAgain() async throws {
        let many = (0..<150).map { Track.ID("m\($0)") }
        rainy.change { $0.albums = [FakeRainy.album("a1", many)] }
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change { $0.missing = Set(many) }
        try await look(run)
        #expect(run.downloads.onlyCopies.count == 150)
        #expect(run.fileNames.count == 150)
        func count() -> Int { rainy.requests.count { $0.hasPrefix("GET /api/tracks/m") } }
        let before = count()
        try await look(run)
        #expect(count() - before == 100)
        rainy.change { $0.missing = [] }
        try await look(run)
        #expect(run.downloads.onlyCopies.isEmpty)
        #expect(rainy.ranges(of: "m0") == [""])
        await run.end()
    }

    @Test func theSongsOfAnAlbumThatIsGoneStay() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change {
            $0.albums = []
            $0.missing = ["s1"]
        }
        try await look(run)
        #expect(run.downloads.collection(.album("a1")) == nil)
        #expect(run.downloads.collections.map(\.target) == [.song("s1"), .song("s2"), .song("s3")])
        #expect(run.fileNames.count == 3)
        #expect(run.downloads.song("s2")?.isGone == true)
        await run.end()
    }

    /// The server hides an album without a file. Its songs still know it.
    @Test func anAlbumWhoseDiskIsAwayStaysAnAlbum() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change {
            $0.missing = ["s1", "s2", "s3"]
            $0.intercept = { request, reply in
                guard request.path == "/api/albums/a1" else { return false }
                try await FakeRainy.notFound(reply)
                return true
            }
        }
        try await look(run)
        #expect(ids(of: .album("a1"), run) == ["s1", "s2", "s3"])
        #expect(run.downloads.collection(.album("a1"))?.isGone == true, "Its page has nothing to show")
        #expect(run.fileNames.count == 3)

        rainy.change { ($0.missing, $0.intercept) = ([], nil) }
        try await look(run)
        #expect(run.downloads.collection(.album("a1"))?.isGone == false)
        await run.end()
    }

    // MARK: Playlists

    @Test func aPlaylistIsOnlyReadWhenItIsAnother() async throws {
        rainy.change { $0.playlists = [.init(id: "p1", name: "Rain", trackIds: ["s1", "t1", "s1"])] }
        let run = try await started()
        run.downloads.download(Playlist(id: "p1"))
        try await run.finish()
        #expect(ids(of: .playlist("p1"), run) == ["s1", "t1", "s1"])
        #expect(run.downloads.collection(.playlist("p1"))?.songCount == 2)
        let count = rainy.count("GET /api/playlists/p1")
        try await look(run)
        #expect(rainy.count("GET /api/playlists/p1") == count)
        #expect(rainy.count("GET /api/playlists") >= 1)

        rainy.change {
            $0.playlists[0].trackIds = ["s2", "s1"]
            $0.playlists[0].updatedAt += 1
        }
        try await look(run)
        #expect(ids(of: .playlist("p1"), run) == ["s2", "s1"])
        #expect(run.downloads.song("t1") == nil)
        #expect(run.state("s2") == .finished)
        #expect(run.fileNames.count == 2)
        await run.end()
    }

    /// A playlist looks the same to the server whether a song was taken out or its file is away.
    @Test func aPlaylistKeepsItsMissingSongs() async throws {
        rainy.change { $0.playlists = [.init(id: "p1", name: "Rain", trackIds: ["s1", "t1", "s2"])] }
        let run = try await started()
        run.downloads.download(Playlist(id: "p1"))
        try await run.finish()
        rainy.change {
            $0.missing = ["t1"]
            $0.playlists[0].trackIds = ["s1", "t1"]
            $0.playlists[0].updatedAt += 1
        }
        try await look(run)
        #expect(ids(of: .playlist("p1"), run) == ["s1", "t1"])
        #expect(run.content("t1") != nil)
        #expect(run.downloads.song("s2") == nil)
        await run.end()
    }

    /// Between two answers, a file can come back. Then the list has it, and the first answer was only old.
    @Test func aSongThatComesBackInBetweenIsNotTakenOut() async throws {
        rainy.change { $0.playlists = [.init(id: "p1", name: "Rain", trackIds: ["s1", "s2"])] }
        let run = try await started()
        run.downloads.download(Playlist(id: "p1"))
        try await run.finish()
        rainy.change { [rainy] in
            $0.missing = ["s2"]
            $0.playlists[0].updatedAt += 1
            $0.intercept = { request, _ in
                // The disk is back right after the list was read.
                if request.path == "/api/tracks" { rainy.change { $0.missing = [] } }
                return false
            }
        }
        try await look(run)
        #expect(ids(of: .playlist("p1"), run) == ["s1", "s2"])
        #expect(run.fileNames.count == 2)
        #expect(rainy.ranges(of: "s2") == [""])
        await run.end()
    }

    @Test func aPlaylistThatIsGoneKeepsItsSongs() async throws {
        rainy.change { $0.playlists = [.init(id: "p1", name: "Rain", trackIds: ["s1", "s2"])] }
        let run = try await started()
        run.downloads.download(Playlist(id: "p1"))
        try await run.finish()
        rainy.change { $0.playlists = [] }
        try await look(run)
        #expect(run.downloads.collection(.playlist("p1"))?.isGone == true)
        #expect(run.downloads.collection(.playlist("p1"))?.playlist?.name == "Rain")
        #expect(run.fileNames.count == 2)
        await run.end()
    }

    // MARK: Favorites

    @Test func favoritesFollowTheStars() async throws {
        rainy.change { $0.stars = ["track/s1", "track/s2", "album/a1"] }
        let run = try await started()
        run.downloads.downloadFavorites()
        try await run.finish()
        #expect(Set(ids(of: .favorites, run) ?? []) == ["s1", "s2"])
        rainy.change { $0.stars = ["track/s2", "track/s3"] }
        try await look(run)
        #expect(Set(ids(of: .favorites, run) ?? []) == ["s2", "s3"])
        #expect(run.fileNames.count == 2)
        rainy.change { $0.missing = ["s2"] }
        try await look(run)
        #expect(run.content("s2") != nil, "It still has its star")
        await run.end()
    }

    /// The server hears of a star later than this device. Until then, the listener is right.
    @Test func aStarTheServerDoesNotHaveYetCounts() async throws {
        rainy.change { $0.stars = ["track/s1", "track/s2"] }
        let run = try await started()
        run.downloads.downloadFavorites()
        try await run.finish()
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/star" else { return false }
                try await reply.send(503)
                return true
            }
        }
        await run.outbox.setStar("s1" as Track.ID, false)
        await run.outbox.setStar("s3" as Track.ID, true)
        try await look(run)
        #expect(ids(of: .favorites, run) == ["s3", "s2"])
        #expect(run.state("s3") == .finished)
        #expect(run.downloads.song("s1") == nil)
        #expect(run.outbox.changes.count == 2)

        // Taken in the end, which changes nothing any more. A try that is still refused would be the one the next line
        // waits for.
        await run.outbox.flush()
        rainy.change { $0.intercept = nil }
        await run.outbox.flush()
        try await run.finish()
        #expect(rainy.now.stars == ["track/s2", "track/s3"])
        #expect(Set(ids(of: .favorites, run) ?? []) == ["s2", "s3"])
        await run.end()
    }

    /// The listener meant the star. That the server lost the file is something else, and nobody said so yet.
    @Test(arguments: [false, true])
    func aStarThatIsTakenBackDoesNotTakeTheLastCopy(isKnown: Bool) async throws {
        rainy.change { $0.stars = ["track/s1", "track/s2"] }
        let run = try await started()
        run.downloads.downloadFavorites()
        try await run.finish()
        rainy.change { $0.missing = ["s1"] }
        if isKnown { try await look(run) }
        rainy.change {
            $0.intercept = { request, reply in
                guard request.path == "/api/star" else { return false }
                try await reply.send(503)
                return true
            }
        }
        for id in ["s1", "s2"] as [Track.ID] { await run.outbox.setStar(id, false) }
        try await look(run)
        #expect(run.content("s1") == FakeRainy.file(of: "s1"))
        #expect(run.downloads.onlyCopies.map(\.id) == ["s1"])
        #expect(run.downloads.song("s2") == nil)
        await run.end()
    }

    @Test func aStarBringsTheSongWithoutWaitingForARound() async throws {
        let run = try await started()
        run.downloads.downloadFavorites()
        try await run.finish()
        await run.outbox.setStar("s1" as Track.ID, true)
        try await until { run.state("s1") == .finished }
        await run.outbox.setStar("s1" as Track.ID, false)
        try await until { run.downloads.song("s1") == nil }
        await run.end()
    }

    // MARK: When

    @Test func roundsAreFifteenMinutesApart() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        let count = rainy.count("GET /api/albums/a1")
        for _ in 1...5 { run.downloads.libraryChanged() }
        try await until { run.time.sleeperCount == 1 }
        run.time.pass(899)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rainy.count("GET /api/albums/a1") == count)
        run.time.pass(1)
        try await until { rainy.count("GET /api/albums/a1") == count + 1 }
        try await run.finish()
        #expect(rainy.count("GET /api/albums/a1") == count + 1)
        await run.end()
    }

    /// Somebody opened the page, so its answer is here anyway.
    @Test func thePageOfAnAlbumTellsAsWell() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change { $0.albums[0].tracks.append(FakeRainy.album("a1", ["s4"]).tracks[0]) }
        let count = rainy.count("GET /api/albums/a1")
        let client = APIClient(try rainy.credential())
        run.downloads.notice(try await client.send(.album("a1")))
        try await until { run.state("s4") == .finished }
        try await run.finish()
        #expect(rainy.count("GET /api/albums/a1") == count + 1, "Only the page's own")
        run.downloads.notice(try await client.send(.me))
        await run.end()
    }

    /// Half an answer is none.
    @Test func whatIsNotKnownForCertainChangesNothing() async throws {
        rainy.change { $0.playlists = [.init(id: "p1", name: "Rain", trackIds: ["s1", "s2"])] }
        let run = try await started()
        run.downloads.download(album)
        run.downloads.download(Playlist(id: "p1"))
        try await run.finish()
        rainy.change {
            $0.move("s3", to: "a9")
            $0.playlists[0].trackIds = []
            $0.playlists[0].updatedAt += 1
            $0.intercept = { request, reply in
                guard request.path.hasPrefix("/api/tracks") else { return false }
                try await reply.send(500)
                return true
            }
        }
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await until { run.isPausing && run.downloads.isIdle }
        #expect(run.downloads.collection(.album("a1"))?.finishedCount == 3)
        #expect(run.downloads.collection(.playlist("p1"))?.finishedCount == 2)
        #expect(run.fileNames.count == 3)
        await run.end()
    }

    // MARK: Other files

    @Test func anotherSoundIsLoadedAndOtherTagsAreNot() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        let old = run.downloads.file(of: "s1")
        rainy.change {
            $0.albums[0].tracks[0].bitrate = 900
            $0.albums[0].tracks[1].title = "Better title"
            $0.music.files = ["s1": FakeRainy.file(of: "better")]
            $0.music.versions = ["s1": 2]
        }
        rainy.change { $0.music.cuts = ["s1": [1000]] }
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await until { run.isPausing }
        #expect(run.downloads.file(of: "s1") == old, "It plays until the other one is there")
        run.time.pass(2)
        try await run.finish()
        #expect(run.content("s1") == FakeRainy.file(of: "better"))
        #expect(run.downloads.song("s2")?.track.title == "Better title")
        #expect(rainy.ranges(of: "s2") == [""])
        #expect(run.fileNames.count == 3)
        await run.end()
    }

    /// The old file plays, and the new one cannot come. Then the server loses the song.
    @Test func theLastCopyIsKnownWhileAnotherFileWaits() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change { $0.albums[0].tracks[0].bitrate = 900 }
        run.freeByteCount = 0
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await until { run.downloads.pause == .noSpace && run.state("s1") == .waiting && run.downloads.isIdle }
        #expect(run.downloads.onlyCopies.isEmpty)
        rainy.change { $0.gone = ["s1"] }
        run.time.pass(900)
        run.downloads.libraryChanged()
        try await until { run.downloads.onlyCopies.map(\.id) == ["s1"] }
        #expect(run.state("s1") == .finished)
        #expect(run.downloads.hasOnlyCopies(.album("a1")))
        #expect(run.content("s1") == FakeRainy.file(of: "s1"))
        await run.end()
    }

    /// Somebody replaces the file, and the server looks for it in the moment in between.
    @Test func aNewFileThatWasAwayForAMomentStillComes() async throws {
        let run = try await started()
        run.downloads.download(album)
        try await run.finish()
        rainy.change {
            $0.albums[0].tracks[0].bitrate = 900
            $0.music.files = ["s1": FakeRainy.file(of: "better")]
            $0.music.versions = ["s1": 2]
            $0.intercept = { request, reply in
                guard request.path == "/api/download/s1" else { return false }
                try await FakeRainy.notFound(reply)
                return true
            }
        }
        try await look(run)
        #expect(run.content("s1") == FakeRainy.file(of: "s1"))
        await run.end()

        rainy.change { $0.intercept = nil }
        let next = try await started()
        try await next.finish()
        #expect(next.content("s1") == FakeRainy.file(of: "better"))
        let count = rainy.ranges(of: "s1").count
        try await look(next)
        #expect(rainy.ranges(of: "s1").count == count, "Once is enough")
        await next.end()
    }

    // MARK: Long lists

    /// Counts the time this thread works, which does not depend on what else the machine does.
    private func milliseconds(_ action: () -> Void) -> Double {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        action()
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1_000_000
    }

    /// Nothing here may hold up a frame for long, and looking at every song for every song takes seconds.
    @Test func thousandsOfSongsDoNotHoldUpTheApp() async throws {
        let many = FakeRainy.album("a2", (0..<5000).map { Track.ID("track-with-a-long-id-\($0)") })
        rainy.change {
            $0.albums.append(many)
            $0.playlists = [.init(id: "p1", name: "Long", trackIds: many.tracks.map(\.id))]
            // Nothing arrives, so that all of them wait.
            $0.intercept = { request, reply in
                guard request.path.hasPrefix("/api/download/") else { return false }
                try await reply.send(500)
                return true
            }
        }
        let run = try await started()
        run.downloads.download(Playlist(id: "p1"))
        run.downloads.download(album)
        try await until { run.downloads.waitingCount > 5000 }
        #expect(run.downloads.collection(.playlist("p1"))?.songCount == 5000)

        let downloads = run.downloads
        let actions: [(String, () -> Void)] = [
            ("Every row asks", { for track in many.tracks { _ = downloads.song(track.id)?.state } }),
            ("Stop", { downloads.stop(.playlist("p1")) }),
            ("Go on", { downloads.download(Playlist(id: "p1")) }),
            ("Download as an album", { downloads.download(many.album) }),
            ("Remove one", { downloads.remove(.song(many.tracks[7].id)) }),
            ("1,000 songs change", {
                for track in many.tracks.prefix(1000) { downloads.song(track.id).map { downloads.update($0) { _ in } } }
            }),
            ("Remove", { downloads.remove(.playlist("p1")) }),
            ("Remove all", { downloads.removeAll() }),
        ]
        for (name, action) in actions {
            let time = milliseconds(action)
            #expect(time < 500, "\(name) took \(time) ms")
        }
        await run.end()
        let next = try await started()
        #expect(next.downloads.collections.isEmpty)
        await next.end()
    }
}
