import Foundation
import Testing
@testable import KitSupport
@testable import RainyModel
@testable import RainyStore

/// What is in the tables, and the files that go with it.
@Suite(.ownDirectory)
struct TablesTests {
    private let now = Date(millisecondsSince1970: 1_700_000_000_000)

    private func open() async -> AccountStore { await AccountStore.open(in: TestDirectory.url) }

    private func names(in directory: String) throws -> Set<String> {
        let url = TestDirectory.url.appending(path: directory)
        return Set(try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)))
    }

    private func track(_ id: Track.ID, _ title: String = "") -> Track {
        var track = Track(id: id)
        track.title = title
        track.starredAt = now
        return track
    }

    private func save(_ downloads: Download..., in store: AccountStore) async throws {
        var edit = DownloadEdit()
        edit.downloads = downloads
        try await store.apply(edit)
    }

    private func saved(_ id: Track.ID, in store: AccountStore) async throws -> Download? {
        try await store.savedDownloads().downloads.first { $0.track.id == id }
    }

    private func remove(_ id: Track.ID, in store: AccountStore) async throws {
        var edit = DownloadEdit()
        edit.removedTracks = [id]
        try await store.apply(edit)
    }

    /// Downloads a song without a server.
    @discardableResult
    private func finish(_ id: Track.ID, in store: AccountStore) async throws -> Download {
        let download = Download(track(id))
        try await save(download, in: store)
        return try await finish(download, in: store)
    }

    private func finish(_ download: Download, in store: AccountStore) async throws -> Download {
        let content = Data(download.track.id.rawValue.utf8)
        try content.write(to: store.file(of: download))
        let finished = download.finished(as: "flac", byteCount: Int64(content.count))
        try await store.finish(download, as: finished)
        return finished
    }

    // MARK: Changes

    @Test func ofStarsAndPositionsOnlyTheLastOneIsKept() async throws {
        let store = await open()
        let contents: [Change.Content] = [
            .star(type: "track", id: "1", isOn: true), .play("1"), .position("1", milliseconds: 1000),
            .star(type: "album", id: "1", isOn: true), .play("1"), .position("1", milliseconds: nil),
            .star(type: "track", id: "1", isOn: false), .position("2", milliseconds: 5),
        ]
        for content in contents { try await store.add(Change(content, at: now)) }
        #expect(try await store.changes().map(\.content) == [
            .play("1"), .star(type: "album", id: "1", isOn: true), .play("1"), .position("1", milliseconds: nil),
            .star(type: "track", id: "1", isOn: false), .position("2", milliseconds: 5),
        ])
        await store.close()
    }

    @Test func aChangeRemembersThatItWasSent() async throws {
        let store = await open()
        var changes = [Change(.play("1"), at: now), Change(.play("2"), at: now + 60)]
        for change in changes { try await store.add(change) }
        try await store.noteAttempt(of: changes[0].id, at: now + 200)
        changes[0].attemptedAt = now + 200
        #expect(try await store.changes() == changes)
        try await store.remove(changes[0])
        #expect(try await store.changes() == [changes[1]])
        await store.close()
    }

    /// A full disk may have kept the later one from being written.
    @Test func aChangeGoesWithTheOlderOnesOfItsItem() async throws {
        let store = await open()
        func star(_ id: String, _ isOn: Bool) -> Change { Change(.star(type: "track", id: id, isOn: isOn), at: now) }
        let (old, other, play) = (star("1", true), star("2", true), Change(.play("1"), at: now))
        for change in [old, other, play] { try await store.add(change) }
        try await store.remove(star("1", false), keeping: old.id)
        #expect(try await store.changes() == [old, other, play])
        try await store.remove(star("1", false))
        #expect(try await store.changes() == [other, play])
        await store.close()
    }

    // MARK: Downloads

    @Test func aDownloadGoesFromPartToFile() async throws {
        let store = await open()
        var download = Download(track("t1", "Rain"))
        (download.totalByteCount, download.etag) = (5, "\"abc\"")
        try await save(download, in: store)
        #expect(try await store.savedDownloads().downloads == [download])
        #expect(store.file(of: "t1") == nil)

        try Data("music".utf8).write(to: store.file(of: download))
        #expect(store.byteCount(of: download) == 5)
        var finished = download.finished(as: "m4a", byteCount: 5)
        try await store.finish(download, as: finished)
        let file = try #require(store.file(of: "t1"))
        #expect(file.pathExtension == "m4a")
        #expect(file.lastPathComponent == finished.fileName)
        #expect(try Data(contentsOf: file) == Data("music".utf8))
        #expect(try names(in: "downloads").count == 1)
        finished.hasDetails = true
        try await save(finished, in: store)
        await store.close()

        let next = await open()
        #expect(next.file(of: "t1") == file)
        #expect(try await next.savedDownloads().downloads == [finished])
        try await remove("t1", in: next)
        #expect(next.file(of: "t1") == nil)
        #expect(try await next.savedDownloads().downloads == [])
        #expect(try names(in: "downloads") == [])
        await next.close()
    }

    @Test func aFailedDownloadWaitsAgainWithoutItsFailure() async throws {
        let store = await open()
        var download = Download(track("t1"))
        download.failure = "missing"
        try await save(download, in: store)
        #expect(try await saved("t1", in: store)?.state == .failed)
        #expect(try await saved("t1", in: store)?.failure == "missing")
        download.failure = nil
        try await save(download, in: store)
        #expect(try await saved("t1", in: store)?.state == .waiting)
        await store.close()
    }

    /// The server can lose a song that is here, which changes nothing about the file.
    @Test func aFinishedDownloadStaysWithAFailure() async throws {
        let store = await open()
        var download = try await finish("t1", in: store)
        download.failure = "gone"
        try await save(download, in: store)
        #expect(try await saved("t1", in: store)?.state == .finished)
        #expect(store.file(of: "t1") != nil)
        await store.close()
    }

    @Test func downloadsKeepTheirPlaceWhenTheyChange() async throws {
        let store = await open()
        try await save(Download(track("t1")), Download(track("t2")), Download(track("t3")), in: store)
        var first = try #require(try await saved("t1", in: store))
        first.etag = "\"abc\""
        try await save(first, in: store)
        #expect(try await store.savedDownloads().downloads.map(\.track.id) == ["t1", "t2", "t3"])
        await store.close()
    }

    /// The song has to play until its next file is there.
    @Test func theOldFilePlaysUntilTheNewOneIsThere() async throws {
        let store = await open()
        let old = try await finish("t1", in: store)
        let file = try #require(store.file(of: "t1"))
        let new = old.startedOver(keepsFile: true)
        try await save(new, in: store)
        #expect(store.file(of: "t1") == file)
        #expect(store.previousByteCount(of: new) == 2)
        await store.close()

        let next = await open()
        #expect(next.file(of: "t1") == file)
        let finished = try await finish(try #require(try await saved("t1", in: next)), in: next)
        #expect(next.file(of: "t1")?.lastPathComponent == finished.fileName)
        #expect(try names(in: "downloads") == [finished.fileName])

        // When none comes, the old one is as good as before.
        let another = finished.startedOver(keepsFile: true)
        try await save(another, in: next)
        try await save(try #require(another.restored(byteCount: 2)), in: next)
        #expect(try await saved("t1", in: next)?.state == .finished)
        #expect(next.file(of: "t1")?.lastPathComponent == finished.fileName)
        #expect(finished.restored(byteCount: 2) == nil, "There is none from before")

        try await save(finished.startedOver(keepsFile: false), in: next)
        #expect(next.file(of: "t1") == nil)
        #expect(try names(in: "downloads") == [])
        await next.close()
    }

    /// The app can end between any two steps.
    @Test func filesAndDatabaseAgreeAfterTheStart() async throws {
        let store = await open()
        try await finish("kept", in: store)
        try await finish("lost", in: store)
        try FileManager.default.removeItem(at: try #require(store.file(of: "lost")))
        let waiting = Download(track("waiting"))
        try await save(waiting, in: store)
        try Data("mus".utf8).write(to: store.file(of: waiting))
        let replaced = try await finish("replaced", in: store).startedOver(keepsFile: true)
        try FileManager.default.removeItem(at: try #require(store.file(of: "replaced")))
        try await save(replaced, in: store)
        try Data("mus".utf8).write(to: TestDirectory.url.appending(path: "downloads/nobody.part"))
        try Data("music".utf8).write(to: TestDirectory.url.appending(path: "downloads/nobody.flac"))
        await store.close()

        let next = await open()
        #expect(next.file(of: "kept") != nil)
        #expect(next.file(of: "lost") == nil)
        #expect(next.file(of: "replaced") == nil)
        for id in ["lost", "replaced"] as [Track.ID] {
            #expect(try await saved(id, in: next)?.state == .waiting)
            #expect(try await saved(id, in: next)?.fileName.hasSuffix(".part") == true)
        }
        let kept = try #require(next.file(of: "kept")).lastPathComponent
        #expect(try names(in: "downloads") == [kept, waiting.fileName])
        await next.close()
    }

    @Test func anIdNeverBecomesPartOfAPath() async throws {
        let long = Track.ID(String(repeating: "x", count: 5000))
        let ids: [Track.ID] = ["../../escaped", "/etc/hosts", "..", "a/b", long]
        let store = await open()
        for id in ids {
            try await finish(id, in: store)
            let file = try #require(store.file(of: id))
            #expect(file.deletingLastPathComponent().lastPathComponent == "downloads")
            #expect(UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil)
            #expect(try Data(contentsOf: file) == Data(id.rawValue.utf8))
        }
        #expect(try names(in: "downloads").count == ids.count)
        try await store.saveCover(Data("picture".utf8), as: "../../cover")
        let cover = try #require(try await store.cover("../../cover"))
        #expect(UUID(uuidString: cover.lastPathComponent) != nil)
        await store.close()
        #expect(try names(in: "") == ["store.sqlite", "downloads", "covers"])
    }

    @Test func withoutADatabaseThereAreNoFiles() async throws {
        let owner = await open()
        try await finish("t0", in: owner)
        let store = await AccountStore.open(in: TestDirectory.url, patience: .zero)
        let download = Download(track("t1"))
        try await save(download, in: store)
        await #expect(throws: NoFiles.self) {
            try await store.finish(download, as: download.finished(as: "flac", byteCount: 1))
        }
        await #expect(throws: NoFiles.self) { try await store.saveCover(Data(), as: "c1") }
        try await remove("t1", in: store)
        #expect(try names(in: "covers") == [])
        #expect(try names(in: "downloads").count == 1, "It belongs to the other one")
        await store.close()
        await owner.close()
    }

    /// Everything of an edit is written, or nothing.
    @Test func anEditThatFailsChangesNothing() async throws {
        let store = await open()
        try await finish("t1", in: store)
        try await store.database.write {
            try $0.execute(sql: """
                CREATE TRIGGER fullDownload BEFORE DELETE ON download BEGIN SELECT RAISE(ABORT, 'full'); END
                """)
        }
        var edit = DownloadEdit()
        edit.collections = [SavedCollection(Collection(.favorites))]
        edit.removedTracks = ["t1"]
        let failing = edit
        await #expect(throws: (any Error).self) { try await store.apply(failing) }
        #expect(try await store.savedDownloads().collections == [])
        #expect(store.file(of: "t1") != nil)
        #expect(try names(in: "downloads").count == 1)
        await store.close()
    }

    // MARK: Collections

    @Test func collectionsKeepTheirSongsAndTheirDetails() async throws {
        let store = await open()
        var album = SavedCollection(Collection(.album, "1"))
        album.album = Album(id: "1")
        album.album?.name = "Rain"
        album.members = ["t1", "t2"]
        album.checkedAt = now
        var list = SavedCollection(Collection(.playlist, "1"))
        list.playlist = Playlist(id: "1", name: "List", updatedAt: now)
        list.members = ["t2", "t3", "t2"]
        list.isStopped = true
        let favorites = SavedCollection(Collection(.favorites))
        var edit = DownloadEdit()
        edit.collections = [album, list, favorites]
        edit.members = [album.collection: album.members, list.collection: list.members]
        try await store.apply(edit)
        #expect(try await store.savedDownloads().collections == [album, list, favorites])

        // The place stays, and so do the songs of a collection that is only described anew.
        album.isGone = true
        edit = DownloadEdit()
        edit.collections = [album]
        edit.removedCollections = [list.collection]
        try await store.apply(edit)
        #expect(try await store.savedDownloads().collections == [album, favorites])
        await store.close()
    }

    // MARK: Positions

    @Test func positionsAreKeptForWhatIsDownloaded() async throws {
        let store = await open()
        try await save(Download(track("e1")), Download(track("e2")), in: store)
        try await store.savePositions(["e1": 5000, "e2": nil, "e3": 7000])
        #expect(try await store.position(in: "e1") == 5000)
        #expect(try await store.position(in: "e2") == .some(nil))
        #expect(try await store.position(in: "e3") == .none)
        try await store.add(Change(.position("e1", milliseconds: 9000), at: now))
        #expect(try await store.position(in: "e1") == 9000)
        try await remove("e1", in: store)
        #expect(try await store.position(in: "e1") == .none)
        await store.close()
    }

    // MARK: Snapshots

    @Test func theAnswersNobodyLooksAtGoFirst() async throws {
        let store = await open()
        let limit = AccountStore.SnapshotLimit(count: 2, bytes: 100)
        func save(_ request: String, bytes: Int = 1, after seconds: TimeInterval) async throws {
            try await store.saveSnapshot(Data(count: bytes), of: request, now: now + seconds, limit: limit)
        }
        func isThere(_ request: String) async throws -> Bool {
            try await store.database.read { db in
                try String.fetchAll(db, sql: "SELECT request FROM snapshot").contains(request)
            }
        }
        try await save("pinned", bytes: 500, after: 0)
        #expect(try await !isThere("pinned"), "It is over the limit alone")
        try await store.saveSnapshot(Data(count: 500), of: "pinned", now: now)
        try await store.setSnapshotPinned(true, of: "pinned")
        try await save("a", after: 1)
        try await save("b", after: 2)
        #expect(try await store.snapshot(of: "a", now: now + 3)?.savedAt == now + 1)
        try await save("c", after: 4)
        #expect(try await isThere("a"))
        #expect(try await !isThere("b"))
        try await save("d", bytes: 100, after: 5)
        #expect(try await !isThere("a"))
        #expect(try await !isThere("c"))
        #expect(try await isThere("d"))

        // A new answer to the same request stays pinned.
        try await save("pinned", bytes: 700, after: 6)
        try await save("e", after: 7)
        try await save("f", after: 8)
        #expect(try await store.snapshot(of: "pinned", now: now)?.content.count == 700)
        try await store.setSnapshotPinned(false, of: "pinned")
        try await save("g", after: 9)
        #expect(try await !isThere("pinned"))
        await store.close()
    }

    @Test func anAnswerIsRemovedButNotTheOneAfterIt() async throws {
        let store = await open()
        try await store.saveSnapshot(Data("old".utf8), of: "home", now: now)
        try await store.saveSnapshot(Data("other".utf8), of: "starred", now: now)
        try await store.saveSnapshot(Data("new".utf8), of: "home", now: now + 1)
        try await store.removeSnapshot(of: "home", savedAt: now)
        #expect(try await store.snapshot(of: "home")?.content == Data("new".utf8))
        try await store.removeSnapshot(of: "home", savedAt: now + 1)
        #expect(try await store.snapshot(of: "home") == nil)
        try await store.removeSnapshot(of: "starred")
        #expect(try await store.snapshot(of: "starred") == nil)
        await store.close()
    }

    @Test func anAnswerCanBeReadWhenNothingCanBeWritten() async throws {
        let store = await open()
        try await store.saveSnapshot(Data("kept".utf8), of: "home", now: now)
        try await store.database.write {
            try $0.execute(sql: """
                CREATE TRIGGER full BEFORE UPDATE ON snapshot BEGIN SELECT RAISE(ABORT, 'full'); END
                """)
        }
        #expect(try await store.snapshot(of: "home", now: now + 1)?.content == Data("kept".utf8))
        await store.close()
    }

    @Test func anAnswerThatWasNeverKeptIsNotThere() async throws {
        let store = await open()
        #expect(try await store.snapshot(of: "home") == nil)
        await store.close()
    }

    // MARK: Covers

    @Test func aCoverIsReplacedWithItsFile() async throws {
        let store = await open()
        #expect(try await store.cover("c1") == nil)
        try await store.saveCover(Data("old".utf8), as: "c1")
        try await store.saveCover(Data("new".utf8), as: "c1")
        try await store.saveCover(Data("other".utf8), as: "c2")
        #expect(try Data(contentsOf: try #require(try await store.cover("c1"))) == Data("new".utf8))
        #expect(try names(in: "covers").count == 2)
        try FileManager.default.removeItem(at: try #require(try await store.cover("c2")))
        try Data().write(to: TestDirectory.url.appending(path: "covers/nobody"))
        await store.close()

        let next = await open()
        #expect(try await next.cover("c2") == nil)
        #expect(try names(in: "covers").count == 1)
        try await next.removeCovers(except: ["c1", "c3"])
        #expect(try await next.cover("c1") != nil)
        try await next.removeCovers(except: [])
        #expect(try await next.cover("c1") == nil)
        #expect(try names(in: "covers") == [])
        await next.close()
    }
}
