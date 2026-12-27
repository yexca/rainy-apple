import Foundation
import GRDB
import RainyModel

/// The original of one song on this device, or on its way here.
public struct Download: Equatable, Sendable {
    public enum State: String, Sendable { case waiting, finished, failed }

    /// The details, to show and play the song without the server.
    public var track: Track
    public private(set) var state = State.waiting
    /// Made here. The server's ids are any text, which must not lead anywhere in the file system.
    public private(set) var fileName = "\(UUID().uuidString).part"
    /// The file from before. It plays until this one takes its place.
    public private(set) var previousFileName: String?
    /// How long the finished file is.
    public private(set) var byteCount: Int64 = 0
    /// How long the server says the file is.
    public var totalByteCount: Int64?
    /// Tells whether the server still has the same file.
    public var etag: String?
    /// Whether the server was asked for what goes with the song, such as its lyrics.
    public var hasDetails = false
    /// A code for what is wrong with it. Setting one ends a download that is not finished, and nil lets it wait for its
    /// turn.
    public var failure: String? {
        didSet { if state != .finished { state = failure == nil ? .waiting : .failed } }
    }

    public init(_ track: Track) { self.track = track }

    /// What it is once the whole file is there.
    /// - Parameter suffix: The extension that goes with the content. It decides whether the system can play the file.
    public func finished(as suffix: String, byteCount: Int64) -> Download {
        var finished = self
        finished.state = .finished
        finished.fileName = "\(fileName.prefix { $0 != "." }).\(suffix)"
        finished.previousFileName = nil
        finished.byteCount = byteCount
        finished.failure = nil
        return finished
    }

    /// The same song from the start, under another name.
    /// - Parameter keepsFile: Whether the file that is there plays until then.
    public func startedOver(keepsFile: Bool) -> Download {
        var new = Download(track)
        new.previousFileName = keepsFile ? playableFileName : nil
        return new
    }

    /// Goes back to the file from before, when there is one.
    /// - Parameter byteCount: How long that one is.
    public func restored(byteCount: Int64) -> Download? {
        guard let previousFileName else { return nil }
        var old = Download(track)
        old.state = .finished
        old.fileName = previousFileName
        old.byteCount = byteCount
        old.hasDetails = hasDetails
        return old
    }

    /// Whether this is the file from before, because a newer one could not be had. Only of one that arrived here is it
    /// known what the server said about its length.
    public var isRestored: Bool { state == .finished && totalByteCount == nil }

    var playableFileName: String? { state == .finished ? fileName : previousFileName }
    var fileNames: Set<String> { Set([fileName, previousFileName].compactMap(\.self)) }
}

/// Something the listener wants to have on this device.
public struct Collection: Hashable, Sendable {
    public enum Kind: String, Sendable { case album, playlist, favorites, track }

    public var kind: Kind
    /// The id of the album, the playlist, or the song; "" for the favorites.
    public var itemId: String

    public init(_ kind: Kind, _ itemId: String = "") {
        self.kind = kind
        self.itemId = itemId
    }
}

/// What is known about a collection.
public struct SavedCollection: Equatable, Sendable {
    public let collection: Collection
    /// The details of an album or a playlist, to show it without the server.
    public var album: Album?
    public var playlist: Playlist?
    /// The songs in their order. The same one can be there twice.
    public var members: [Track.ID] = []
    /// When the server told what is in it. Nil when it has not yet.
    public var checkedAt: Date?
    /// The listener stopped the download.
    public var isStopped = false
    /// The server does not have it any more.
    public var isGone = false

    public init(_ collection: Collection) { self.collection = collection }
}

/// Changes to the downloads that belong together. All of them are written or none.
public struct DownloadEdit: Sendable {
    /// Added, or changed. Their songs stay as they are.
    public var collections: [SavedCollection] = []
    /// The songs of these collections.
    public var members: [Collection: [Track.ID]] = [:]
    public var removedCollections: [Collection] = []
    /// Added, or changed.
    public var downloads: [Download] = []
    public var removedTracks: [Track.ID] = []
    /// Requests whose answers were kept for the removed songs.
    public var removedSnapshots: [String] = []

    public init() {}
}

// MARK: - Files

extension AccountStore {
    /// The original of a song that can be played. Answers at once.
    public func file(of track: Track.ID) -> URL? { files.withLock { $0[track] } }

    /// Where the file of a download is, or is going to be.
    public func file(of download: Download) -> URL { directory.downloads.appending(path: download.fileName) }

    /// How much of the file of a download is there.
    public func byteCount(of download: Download) -> Int64 { byteCount(of: download.fileName) }

    /// How long the file from before is.
    public func previousByteCount(of download: Download) -> Int64 {
        download.previousFileName.map(byteCount) ?? 0
    }

    private func byteCount(of name: String) -> Int64 {
        let path = AccountDirectory.path(of: directory.downloads.appending(path: name))
        return (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
    }

    /// Room on the disk for what the listener asked for; nil when the system does not say.
    public var freeByteCount: Int64? {
        // A URL remembers what it was asked before.
        let directory = URL(filePath: AccountDirectory.path(of: directory.url))
        let keys: Set<URLResourceKey> = [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ]
        guard let values = try? directory.resourceValues(forKeys: keys) else { return nil }
        // Some disks do not know the first one and say 0.
        if let count = values.volumeAvailableCapacityForImportantUsage, count > 0 { return count }
        return values.volumeAvailableCapacity.map(Int64.init)
    }

    /// Whether something was not written because the disk is full.
    public static func isDiskFull(_ error: any Error) -> Bool {
        switch error {
        case let error as DatabaseError: error.resultCode == .SQLITE_FULL
        case let error as CocoaError:
            error.code == .fileWriteOutOfSpace || error.underlying.map(isDiskFull) == true
        case let error as POSIXError: error.code == .ENOSPC
        default: false
        }
    }
}

// MARK: - Downloads

extension AccountStore {
    /// Everything there is, in the order it was added.
    public func savedDownloads() async throws -> (downloads: [Download], collections: [SavedCollection]) {
        try await database.read { db in (try Download.all(in: db), try SavedCollection.all(in: db)) }
    }

    /// Writes changes, and removes the files that nobody needs after them. Whoever plays one of them right now does not
    /// notice.
    public func apply(_ edit: DownloadEdit) async throws {
        let removed = Set(edit.removedTracks)
        let playable = files.withLock { files in
            defer { for track in removed { files[track] = nil } }
            return files.filter { removed.contains($0.key) }
        }
        let unused: Set<String>
        do {
            unused = try await database.write { try edit.write(to: $0) }
        } catch {
            files.withLock { $0.merge(playable) { _, old in old } }
            throw error
        }
        guard isLasting else { return }
        files.withLock { files in
            for download in edit.downloads where !removed.contains(download.track.id) {
                files[download.track.id] = download.playableFileName.map { directory.downloads.appending(path: $0) }
            }
        }
        for name in unused { try? FileManager.default.removeItem(at: directory.downloads.appending(path: name)) }
    }

    /// Makes a file that is complete the song's original.
    /// - Parameter finished: `finished(as:byteCount:)` of the download.
    public func finish(_ download: Download, as finished: Download) async throws {
        guard isLasting else { throw NoFiles() }
        let (part, original) = (file(of: download), file(of: finished))
        // Otherwise a power failure could leave a name without the content.
        let handle = try FileHandle(forUpdating: part)
        try handle.synchronize()
        try handle.close()
        try FileManager.default.moveItem(at: part, to: original)
        do {
            var edit = DownloadEdit()
            edit.downloads = [finished]
            try await apply(edit)
        } catch {
            // The next try does not have to load it again.
            try? FileManager.default.moveItem(at: original, to: part)
            throw error
        }
    }

    /// Brings the database and the files together after the app ended in between. Returns those that can be played.
    static func reconcileDownloads(in directory: AccountDirectory, _ db: Database) throws -> [Track.ID: URL] {
        let present = try names(in: directory.downloads)
        var (known, playable): (Set<String>, [Track.ID: URL]) = ([], [:])
        for var download in try Download.all(in: db) {
            if let name = download.playableFileName, !present.contains(name) {
                download = download.withoutPlayableFile
                try download.save(in: db)
            }
            if let name = download.playableFileName {
                playable[download.track.id] = directory.downloads.appending(path: name)
            }
            known.formUnion(download.fileNames)
        }
        for name in present.subtracting(known) {
            try? FileManager.default.removeItem(at: directory.downloads.appending(path: name))
        }
        return playable
    }

    static func names(in directory: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: AccountDirectory.path(of: directory)))
    }
}

extension DownloadEdit {
    /// - Returns: The files that no download has any more.
    fileprivate func write(to db: Database) throws -> Set<String> {
        var unused: Set<String> = []
        for collection in collections { try collection.save(in: db) }
        for (collection, tracks) in members { try collection.setMembers(tracks, in: db) }
        for collection in removedCollections {
            try db.execute(sql: "DELETE FROM collection WHERE kind = ? AND itemId = ?", arguments: collection.key)
        }
        for download in downloads {
            unused.formUnion(try Download.fileNames(of: download.track.id, in: db))
            try download.save(in: db)
            unused.subtract(download.fileNames)
        }
        for track in removedTracks {
            unused.formUnion(try Download.fileNames(of: track, in: db))
            try db.execute(sql: "DELETE FROM download WHERE trackId = ?", arguments: [track.rawValue])
        }
        for request in removedSnapshots {
            try db.execute(sql: "DELETE FROM snapshot WHERE request = ?", arguments: [request])
        }
        return unused
    }
}

private extension Download {
    /// The file is gone, so the song waits for another one.
    var withoutPlayableFile: Download {
        guard state == .finished else {
            var download = self
            download.previousFileName = nil
            return download
        }
        return startedOver(keepsFile: false)
    }

    init(_ row: Row, _ decoder: JSONDecoder) throws {
        track = try decoder.decode(Track.self, from: row["track"])
        guard let state = State(rawValue: row["state"]) else { throw UnreadableRow() }
        self.state = state
        fileName = row["fileName"]
        previousFileName = row["previousFileName"]
        byteCount = row["byteCount"]
        totalByteCount = row["totalByteCount"]
        etag = row["etag"]
        hasDetails = row["hasDetails"]
        failure = row["failure"]
    }

    static func all(in db: Database) throws -> [Download] {
        let decoder = JSONDecoder()
        return try Row.fetchAll(db, sql: "SELECT * FROM download ORDER BY number").map { try Download($0, decoder) }
    }

    static func fileNames(of track: Track.ID, in db: Database) throws -> [String] {
        let row = try Row.fetchOne(
            db, sql: "SELECT fileName, previousFileName FROM download WHERE trackId = ?", arguments: [track.rawValue]
        )
        return row.map { [$0["fileName"], $0["previousFileName"]].compactMap(\.self) } ?? []
    }

    func save(in db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO download (
                    trackId, state, fileName, previousFileName, byteCount, totalByteCount, etag, track, hasDetails,
                    failure
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (trackId) DO UPDATE SET
                    state = excluded.state, fileName = excluded.fileName,
                    previousFileName = excluded.previousFileName, byteCount = excluded.byteCount,
                    totalByteCount = excluded.totalByteCount, etag = excluded.etag, track = excluded.track,
                    hasDetails = excluded.hasDetails, failure = excluded.failure
                """,
            arguments: [
                track.id.rawValue, state.rawValue, fileName, previousFileName, byteCount, totalByteCount, etag,
                try JSONEncoder().encode(track), hasDetails, failure,
            ]
        )
    }
}

// MARK: - Collections

private extension Collection {
    var key: StatementArguments { [kind.rawValue, itemId] }

    func setMembers(_ tracks: [Track.ID], in db: Database) throws {
        let number = try Int64.fetchOne(
            db, sql: "SELECT number FROM collection WHERE kind = ? AND itemId = ?", arguments: key
        )
        guard let number else { return }
        try db.execute(sql: "DELETE FROM member WHERE collection = ?", arguments: [number])
        let insert = try db.makeStatement(sql: "INSERT INTO member (collection, position, trackId) VALUES (?, ?, ?)")
        for (position, track) in tracks.enumerated() {
            try insert.execute(arguments: [number, position, track.rawValue])
        }
    }
}

private extension SavedCollection {
    static func all(in db: Database) throws -> [SavedCollection] {
        var members: [Int64: [Track.ID]] = [:]
        let rows = try Row.fetchCursor(db, sql: "SELECT collection, trackId FROM member ORDER BY collection, position")
        while let row = try rows.next() { members[row["collection"], default: []].append(Track.ID(row["trackId"])) }
        return try Row.fetchAll(db, sql: "SELECT * FROM collection ORDER BY number").map { row in
            var collection = try SavedCollection(row)
            collection.members = members[row["number"]] ?? []
            return collection
        }
    }

    init(_ row: Row) throws {
        guard let kind = Collection.Kind(rawValue: row["kind"]) else { throw UnreadableRow() }
        self.init(Collection(kind, row["itemId"]))
        if let item = row["item"] as Data? {
            switch kind {
            case .album: album = try JSONDecoder().decode(Album.self, from: item)
            case .playlist: playlist = try JSONDecoder().decode(Playlist.self, from: item)
            case .favorites, .track: break
            }
        }
        checkedAt = (row["checkedAt"] as Int64?).map(Date.init(millisecondsSince1970:))
        isStopped = row["isStopped"]
        isGone = row["isGone"]
    }

    func save(in db: Database) throws {
        let item = try album.map { try JSONEncoder().encode($0) } ?? playlist.map { try JSONEncoder().encode($0) }
        try db.execute(
            sql: """
                INSERT INTO collection (kind, itemId, item, checkedAt, isStopped, isGone) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT (kind, itemId) DO UPDATE SET
                    item = excluded.item, checkedAt = excluded.checkedAt, isStopped = excluded.isStopped,
                    isGone = excluded.isGone
                """,
            arguments: [
                collection.kind.rawValue, collection.itemId, item, checkedAt?.millisecondsSince1970, isStopped, isGone,
            ]
        )
    }
}

// MARK: - Positions

/// Where the listener is in the episodes that are downloaded, as far as this device knows. Of any other episode, only
/// the server knows, and without it that one cannot play anyway.
extension AccountStore {
    /// In milliseconds: nil when nobody knows, `.some(nil)` when there is none.
    public func position(in track: Track.ID) async throws -> Int64?? {
        try await database.read { db in
            try Row.fetchOne(
                db, sql: "SELECT milliseconds FROM position WHERE trackId = ?", arguments: [track.rawValue]
            ).map { $0["milliseconds"] }
        }
    }

    public func savePositions(_ positions: [Track.ID: Int64?]) async throws {
        try await database.write { db in
            for (track, milliseconds) in positions { try Self.savePosition(milliseconds, in: track, db) }
        }
    }

    static func savePosition(_ milliseconds: Int64?, in track: Track.ID, _ db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO position (trackId, milliseconds) SELECT trackId, ? FROM download WHERE trackId = ?
                ON CONFLICT (trackId) DO UPDATE SET milliseconds = excluded.milliseconds
                """,
            arguments: [milliseconds, track.rawValue]
        )
    }
}
