import Foundation
import RainyModel
import Testing
@testable import KitSupport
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

    /// Downloads a song without a server.
    private func finish(_ id: Track.ID, in store: AccountStore) async throws -> URL {
        let download = Download(track(id))
        try await store.save(download)
        try Data(id.rawValue.utf8).write(to: store.file(of: download))
        try await store.finish(download, as: "flac")
        return try #require(store.file(of: id))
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
        try await store.remove(changes[0].id)
        #expect(try await store.changes() == [changes[1]])
        await store.close()
    }

    // MARK: Downloads

    @Test func aDownloadGoesFromPartToFile() async throws {
        let store = await open()
        var download = Download(track("t1", "Rain"))
        (download.byteCount, download.totalByteCount, download.etag) = (3, 5, "\"abc\"")
        try await store.save(download)
        #expect(try await store.downloads() == [download])
        #expect(store.file(of: "t1") == nil)

        try Data("music".utf8).write(to: store.file(of: download))
        download.byteCount = 5
        try await store.finish(download, as: "m4a")
        let file = try #require(store.file(of: "t1"))
        #expect(file.pathExtension == "m4a")
        #expect(try Data(contentsOf: file) == Data("music".utf8))
        #expect(try names(in: "downloads").count == 1)
        #expect(try await store.download(of: "t1")?.state == .finished)
        await store.close()

        let next = await open()
        #expect(next.file(of: "t1") == file)
        #expect(try await next.download(of: "t1")?.track == download.track)
        try await next.removeDownload(of: "t1")
        #expect(next.file(of: "t1") == nil)
        #expect(try await next.downloads() == [])
        #expect(try names(in: "downloads") == [])
        await next.close()
    }

    @Test func aFailedDownloadWaitsAgainWithoutItsFailure() async throws {
        let store = await open()
        var download = Download(track("t1"))
        download.failure = "missing"
        try await store.save(download)
        #expect(try await store.download(of: "t1")?.state == .failed)
        #expect(try await store.download(of: "t1")?.failure == "missing")
        download.failure = nil
        try await store.save(download)
        #expect(try await store.download(of: "t1")?.state == .waiting)
        await store.close()
    }

    @Test func downloadsKeepTheirPlaceWhenTheyChange() async throws {
        let store = await open()
        for id in ["t1", "t2", "t3"] as [Track.ID] { try await store.save(Download(track(id))) }
        var first = try #require(try await store.download(of: "t1"))
        first.byteCount = 100
        try await store.save(first)
        #expect(try await store.downloads().map(\.track.id) == ["t1", "t2", "t3"])
        await store.close()
    }

    /// The app can end between any two steps.
    @Test func filesAndDatabaseAgreeAfterTheStart() async throws {
        let store = await open()
        _ = try await finish("kept", in: store)
        try FileManager.default.removeItem(at: try await finish("lost", in: store))
        let waiting = Download(track("waiting"))
        try await store.save(waiting)
        try Data("mus".utf8).write(to: store.file(of: waiting))
        try Data("mus".utf8).write(to: TestDirectory.url.appending(path: "downloads/nobody.part"))
        try Data("music".utf8).write(to: TestDirectory.url.appending(path: "downloads/nobody.flac"))
        await store.close()

        let next = await open()
        #expect(next.file(of: "kept") != nil)
        #expect(next.file(of: "lost") == nil)
        #expect(try await next.download(of: "lost")?.state == .waiting)
        #expect(try await next.download(of: "lost")?.fileName.hasSuffix(".part") == true)
        let kept = try #require(next.file(of: "kept")).lastPathComponent
        #expect(try names(in: "downloads") == [kept, waiting.fileName])
        await next.close()
    }

    @Test func anIdNeverBecomesPartOfAPath() async throws {
        let long = Track.ID(String(repeating: "x", count: 5000))
        let ids: [Track.ID] = ["../../escaped", "/etc/hosts", "..", "a/b", long]
        let store = await open()
        for id in ids {
            let file = try await finish(id, in: store)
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
        let store = await AccountStore.open(in: TestDirectory.url, patience: .zero)
        let download = Download(track("t1"))
        try await store.save(download)
        await #expect(throws: NoFiles.self) { try await store.finish(download, as: "flac") }
        await #expect(throws: NoFiles.self) { try await store.saveCover(Data(), as: "c1") }
        try await store.removeDownload(of: "t1")
        #expect(try names(in: "covers") == [])
        await store.close()
        await owner.close()
    }

    // MARK: Collections

    @Test func aSongStaysAsLongAsACollectionHasIt() async throws {
        let store = await open()
        for id in ["t1", "t2", "t3"] as [Track.ID] { try await store.save(Download(track(id))) }
        let (album, list) = (Collection(.album, "1"), Collection(.playlist, "1"))
        try await store.save(album, members: ["t1", "t2"])
        try await store.save(list, members: ["t2", "t3", "t2"])
        try await store.save(Collection(.favorites), members: [])
        #expect(try await store.collections() == [album, list, Collection(.favorites)])
        #expect(try await store.members(of: list) == ["t2", "t3", "t2"])
        #expect(try await store.unclaimedDownloads() == [])

        try await store.save(list, members: ["t2"])
        #expect(try await store.unclaimedDownloads() == ["t3"])
        try await store.remove(album)
        #expect(try await store.unclaimedDownloads() == ["t1", "t3"])
        #expect(try await store.members(of: album) == [])
        #expect(try await store.collections() == [list, Collection(.favorites)])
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
        try await next.removeCover("c1")
        #expect(try await next.cover("c1") == nil)
        #expect(try names(in: "covers") == [])
        await next.close()
    }
}
