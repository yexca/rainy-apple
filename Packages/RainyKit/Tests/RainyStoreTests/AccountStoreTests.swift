import Foundation
import RainyModel
import Testing
@testable import KitSupport
@testable import RainyStore

/// Opening, closing, and what is done when that does not work.
@Suite(.ownDirectory)
struct AccountStoreTests {
    private var directory: URL { TestDirectory.url.appending(path: "account") }
    private var database: URL { directory.appending(path: "store.sqlite") }
    private var aside: URL { directory.appending(path: "store.broken.sqlite") }
    private let play = Change(.play("t1"), at: Date(millisecondsSince1970: 1_700_000_000_123))

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    private func names(in directory: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)))
    }

    /// Leaves a database with one play.
    private func fill() async throws {
        let store = await AccountStore.open(in: directory)
        try await store.add(play)
        await store.close()
    }

    @Test func whatWasWrittenIsThereTheNextTime() async throws {
        try await fill()
        let store = await AccountStore.open(in: directory)
        #expect(store.isLasting)
        #expect(try await store.changes() == [play])
        await store.close()
    }

    @Test func aClosedStoreTakesNothing() async throws {
        let store = await AccountStore.open(in: directory)
        await store.close()
        await store.close()
        await #expect(throws: (any Error).self) { try await store.add(play) }
        await #expect(throws: (any Error).self) { try await store.changes() }
    }

    // MARK: Broken, newer, and older files

    @Test func aFileThatIsNoDatabaseIsSetAside() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let garbage = Data("This is no database. ".utf8) + Data(repeating: 7, count: 8192)
        try garbage.write(to: database)
        let store = await AccountStore.open(in: directory)
        #expect(store.isLasting)
        #expect(try Data(contentsOf: aside) == garbage)
        try await store.add(play)
        await store.close()
        // The new one stays.
        let next = await AccountStore.open(in: directory)
        #expect(try await next.changes() == [play])
        await next.close()
    }

    @Test(arguments: [
        "UPDATE change SET id = 'nobody'",
        "UPDATE change SET kind = 'dance'",
        "INSERT INTO download VALUES ('t1', 'waiting', 'a.part', NULL, 0, NULL, NULL, 'no JSON', 0, NULL, 1)",
        "DROP TABLE change",
    ])
    func aDatabaseNobodyCanReadIsSetAside(damage: String) async throws {
        try await fill()
        try execute(damage, on: database)
        let store = await AccountStore.open(in: directory)
        #expect(store.isLasting)
        #expect(try await store.changes() == [])
        #expect(exists(aside))
        await store.close()
    }

    @Test func aDamagedFileIsSetAside() async throws {
        try await fill()
        var bytes = try Data(contentsOf: database)
        // The first page stays, so it still looks like a database.
        bytes.replaceSubrange(4096..., with: Data(repeating: 0xFF, count: bytes.count - 4096))
        try bytes.write(to: database)
        let store = await AccountStore.open(in: directory)
        #expect(store.isLasting)
        #expect(try Data(contentsOf: aside) == bytes)
        await store.close()
    }

    @Test func aNewerDatabaseIsLeftAlone() async throws {
        try await fill()
        let song = directory.appending(path: "downloads/of-the-newer-version.flac")
        try Data("music".utf8).write(to: song)
        try execute("INSERT INTO grdb_migrations VALUES ('from the future')", on: database)
        let before = try Data(contentsOf: database)

        let store = await AccountStore.open(in: directory)
        #expect(!store.isLasting)
        #expect(try await store.changes() == [])
        try await store.add(play)
        #expect(try await store.changes() == [play])
        await store.close()
        #expect(try Data(contentsOf: database) == before)
        #expect(exists(song))
        #expect(!exists(aside))
    }

    @Test func anOlderDatabaseIsBroughtUpToDate() async throws {
        try await fill()
        let newer = SchemaStep.all + [
            SchemaStep(name: "next", sql: "ALTER TABLE change ADD COLUMN note TEXT; UPDATE change SET object = 't2'"),
        ]
        for _ in 1...2 {
            let store = await AccountStore.open(in: directory, schema: newer)
            #expect(store.isLasting)
            // Done once, and with what was there.
            #expect(try await store.changes().map(\.content) == [.play("t2")])
            await store.close()
        }
        #expect(!exists(aside))
    }

    /// This is the file as the first version wrote it. It has to open in every later one, so it never changes.
    @Test func theDatabaseOfTheFirstVersionOpens() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try execute(
            """
            CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);
            INSERT INTO grdb_migrations VALUES ('1');
            CREATE TABLE download (
                trackId TEXT NOT NULL UNIQUE, state TEXT NOT NULL, fileName TEXT NOT NULL UNIQUE,
                previousFileName TEXT, byteCount INTEGER NOT NULL, totalByteCount INTEGER, etag TEXT,
                track BLOB NOT NULL, hasDetails INTEGER NOT NULL, failure TEXT, number INTEGER PRIMARY KEY
            );
            CREATE TABLE position (
                trackId TEXT NOT NULL PRIMARY KEY REFERENCES download (trackId) ON DELETE CASCADE,
                milliseconds INTEGER
            );
            CREATE TABLE collection (
                kind TEXT NOT NULL, itemId TEXT NOT NULL, item BLOB, checkedAt INTEGER, isStopped INTEGER NOT NULL,
                isGone INTEGER NOT NULL, number INTEGER PRIMARY KEY, UNIQUE (kind, itemId)
            );
            CREATE TABLE member (
                collection INTEGER NOT NULL REFERENCES collection ON DELETE CASCADE, position INTEGER NOT NULL,
                trackId TEXT NOT NULL, PRIMARY KEY (collection, position)
            ) WITHOUT ROWID;
            CREATE TABLE change (
                id TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, object TEXT NOT NULL, value INTEGER,
                occurredAt INTEGER NOT NULL, attemptedAt INTEGER, number INTEGER PRIMARY KEY
            );
            CREATE TABLE snapshot (
                request TEXT NOT NULL PRIMARY KEY, savedAt INTEGER NOT NULL, usedAt INTEGER NOT NULL,
                isPinned INTEGER NOT NULL DEFAULT 0, content BLOB NOT NULL
            );
            CREATE TABLE cover (coverArt TEXT NOT NULL PRIMARY KEY, fileName TEXT NOT NULL UNIQUE);
            INSERT INTO download VALUES
                ('t1', 'waiting', 'A.part', NULL, 0, 10, '"e"', '{"id":"t1","title":"Rain"}', 0, NULL, 1);
            INSERT INTO position VALUES ('t1', 6000);
            INSERT INTO collection VALUES ('album', 'a1', '{"id":"a1","name":"Weather"}', 7000, 1, 0, 1);
            INSERT INTO member VALUES (1, 0, 't1');
            INSERT INTO change VALUES ('6F9619FF-8B86-D011-B42D-00C04FC964FF', 'play', 't1', NULL, 1000, 2000, 1);
            INSERT INTO change VALUES ('6F9619FF-8B86-D011-B42D-00C04FC964FE', 'star.album', 'a1', 1, 3000, NULL, 2);
            INSERT INTO change VALUES ('6F9619FF-8B86-D011-B42D-00C04FC964FD', 'position', 'e1', 4500, 4000, NULL, 3);
            INSERT INTO change VALUES ('6F9619FF-8B86-D011-B42D-00C04FC964FC', 'position', 'e2', NULL, 5000, NULL, 4);
            INSERT INTO snapshot VALUES ('home', 1000, 1000, 1, '{}');
            """,
            on: database
        )
        let store = await AccountStore.open(in: directory)
        #expect(store.isLasting)
        let changes = try await store.changes()
        #expect(changes.map(\.content) == [
            .play("t1"), .star(type: "album", id: "a1", isOn: true), .position("e1", milliseconds: 4500),
            .position("e2", milliseconds: nil),
        ])
        #expect(changes.map(\.occurredAt.millisecondsSince1970) == [1000, 3000, 4000, 5000])
        #expect(changes[0].attemptedAt == Date(millisecondsSince1970: 2000))
        let (downloads, collections) = try await store.savedDownloads()
        #expect(downloads.map(\.track.title) == ["Rain"])
        #expect(downloads.map(\.fileName) == ["A.part"])
        #expect(downloads.map(\.totalByteCount) == [10])
        #expect(downloads.map(\.etag) == ["\"e\""])
        #expect(try await store.position(in: "t1") == 6000)
        #expect(collections.map(\.collection) == [Collection(.album, "a1")])
        #expect(collections.map(\.album?.name) == ["Weather"])
        #expect(collections.map(\.members) == [["t1"]])
        #expect(collections.map(\.checkedAt) == [Date(millisecondsSince1970: 7000)])
        #expect(collections.map(\.isStopped) == [true])
        #expect(try await store.snapshot(of: "home")?.content == Data("{}".utf8))
        await store.close()
    }

    // MARK: One at a time

    @Test func onlyOneHasTheDirectoryOpen() async throws {
        let first = await AccountStore.open(in: directory)
        try await first.add(play)
        let second = await AccountStore.open(in: directory, patience: .zero)
        #expect(!second.isLasting)
        #expect(try await second.changes() == [], "It would send them again")
        try await second.add(Change(.play("t2"), at: .now))
        #expect(try await first.changes() == [play])
        await second.close()

        await first.close()
        let third = await AccountStore.open(in: directory, patience: .zero)
        #expect(third.isLasting)
        #expect(try await third.changes() == [play])
        #expect(!exists(aside))
        await third.close()
    }

    @Test func theNextOneWaitsForTheLastOneToClose() async throws {
        let first = await AccountStore.open(in: directory)
        async let second = AccountStore.open(in: directory, patience: .seconds(30))
        try await Task.sleep(for: .milliseconds(100))
        try await first.add(play)
        await first.close()
        let opened = await second
        #expect(opened.isLasting)
        #expect(try await opened.changes() == [play])
        await opened.close()
    }

    // MARK: No room, no permission

    @Test func aFullDiskLosesNothingThatWasThere() async throws {
        let store = await AccountStore.open(in: directory)
        try await store.add(play)
        try await store.database.write { try $0.execute(sql: "PRAGMA max_page_count = 1") }
        await #expect(throws: (any Error).self) {
            try await store.saveSnapshot(Data(count: 100_000), of: "home")
        }
        #expect(try await store.changes() == [play])
        await store.close()
        let next = await AccountStore.open(in: directory)
        #expect(try await next.changes() == [play])
        await next.close()
    }

    @Test func aDatabaseNobodyMayReadIsLeftAlone() async throws {
        try await fill()
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: database.path())
        let store = await AccountStore.open(in: directory)
        #expect(!store.isLasting)
        await store.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: database.path())
        #expect(try names(in: directory) == ["store.sqlite", "downloads", "covers"])
        let next = await AccountStore.open(in: directory)
        #expect(try await next.changes() == [play])
        await next.close()
    }

    // MARK: The directory

    @Test func theDirectoryStaysOutOfBackups() async throws {
        let store = await AccountStore.open(in: directory)
        // A URL remembers what it was asked before.
        let values = try URL(filePath: directory.path()).resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
        await store.close()
    }

    #if !targetEnvironment(simulator) // Its files have no protection.
    /// Without this, a device that is locked could not go on with what it has.
    @Test func aLockedDeviceCanReadAndWrite() async throws {
        let store = await AccountStore.open(in: directory)
        try await store.add(play)
        for name in ["", "store.sqlite", "downloads", "covers"] {
            let path = directory.appending(path: name).path(percentEncoded: false)
            let protection = try FileManager.default.attributesOfItem(atPath: path)[.protectionKey]
            #expect(protection as? FileProtectionType == .completeUntilFirstUserAuthentication, "\(name)")
        }
        await store.close()
    }
    #endif

    @Test func removingLeavesNothing() async throws {
        let store = await AccountStore.open(in: directory)
        try Data().write(to: directory.appending(path: "queue.json"))
        await store.remove()
        #expect(try names(in: TestDirectory.url) == [])
        await #expect(throws: (any Error).self) { try await store.add(play) }
        #expect(!exists(directory))
    }

    @Test func aRemovalThatWasCutOffIsFinishedLater() async throws {
        try await fill()
        let left = TestDirectory.url.appending(path: "old-1.removed/downloads")
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try Data("music".utf8).write(to: left.appending(path: "a.flac"))
        await AccountStore.finishRemovals(in: TestDirectory.url)
        #expect(try names(in: TestDirectory.url) == ["account"])
        #expect(exists(database))
        await AccountStore.finishRemovals(in: TestDirectory.url.appending(path: "nowhere"))
    }

    @Test func aDirectoryNobodyWantsAnyMoreIsRemovedLater() async throws {
        let store = await AccountStore.open(in: directory)
        store.markForRemoval()
        try await store.add(play)
        await store.close()
        // Somebody has it again, and closes it.
        await AccountStore.open(in: directory).close()
        await AccountStore.finishRemovals(in: TestDirectory.url)
        #expect(exists(database))

        let last = await AccountStore.open(in: directory)
        last.markForRemoval()
        await last.close()
        await AccountStore.finishRemovals(in: TestDirectory.url)
        #expect(try names(in: TestDirectory.url) == [])
    }
}
