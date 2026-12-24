import Foundation
import GRDB
import RainyModel

/// The original of one song on this device, or on its way here.
public struct Download: Equatable, Sendable {
    public enum State: String, Sendable { case waiting, finished, failed }

    /// The details, to show and play the song without the server.
    public var track: Track
    public internal(set) var state = State.waiting
    /// Made here. The server's ids are any text, which must not lead anywhere in the file system.
    public internal(set) var fileName = "\(UUID().uuidString).part"
    /// How much of the file is there.
    public var byteCount: Int64 = 0
    /// How long the server says the file is.
    public var totalByteCount: Int64?
    /// Tells whether the server still has the same file.
    public var etag: String?
    /// A code for why it is not there. Setting one ends the download, nil lets it wait for its turn.
    public var failure: String? {
        didSet { if state != .finished { state = failure == nil ? .waiting : .failed } }
    }

    public init(_ track: Track) { self.track = track }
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

// MARK: - Downloads

extension AccountStore {
    /// The finished original of a song. Answers at once.
    public func file(of track: Track.ID) -> URL? {
        files.withLock { $0[track] }.map { directory.downloads.appending(path: $0) }
    }

    /// Where the file of a download is, or is going to be.
    public func file(of download: Download) -> URL { directory.downloads.appending(path: download.fileName) }

    /// In the order they were added.
    public func downloads() async throws -> [Download] {
        try await database.read(Download.all)
    }

    public func download(of track: Track.ID) async throws -> Download? {
        try await database.read { try Download.find(track, in: $0) }
    }

    /// Adds a download, or changes the one of the same song.
    public func save(_ download: Download) async throws {
        try await database.write { try download.save(in: $0) }
    }

    /// Makes a file that is complete the song's original.
    /// - Parameter suffix: The extension that goes with the content. It decides whether the system can play the file.
    public func finish(_ download: Download, as suffix: String) async throws {
        guard isLasting else { throw NoFiles() }
        var finished = download
        finished.state = .finished
        finished.fileName = "\(download.stem).\(suffix)"
        let (part, original) = (file(of: download), file(of: finished))
        // Otherwise a power failure could leave a name without the content.
        let handle = try FileHandle(forUpdating: part)
        try handle.synchronize()
        try handle.close()
        try FileManager.default.moveItem(at: part, to: original)
        do {
            try await database.write { [finished] in try finished.save(in: $0) }
        } catch {
            // The next try does not have to load it again.
            try? FileManager.default.moveItem(at: original, to: part)
            throw error
        }
        files.withLock { $0[finished.track.id] = finished.fileName }
    }

    /// Removes a song from this device. Whoever plays the file right now does not notice.
    public func removeDownload(of track: Track.ID) async throws {
        files.withLock { $0[track] = nil }
        let removed = try await database.write { db in
            let download = try Download.find(track, in: db)
            try db.execute(sql: "DELETE FROM download WHERE trackId = ?", arguments: [track.rawValue])
            return download
        }
        if let removed, isLasting { try? FileManager.default.removeItem(at: file(of: removed)) }
    }

    /// Brings the database and the files together after the app ended in between. Returns the finished ones.
    static func reconcileDownloads(in directory: AccountDirectory, _ db: Database) throws -> [Track.ID: String] {
        let present = try names(in: directory.downloads)
        var (known, finished): (Set<String>, [Track.ID: String]) = ([], [:])
        for var download in try Download.all(in: db) {
            if download.state == .finished {
                if present.contains(download.fileName) {
                    finished[download.track.id] = download.fileName
                } else {
                    var again = Download(download.track)
                    again.totalByteCount = download.totalByteCount
                    download = again
                    try download.save(in: db)
                }
            }
            known.insert(download.fileName)
        }
        for name in present.subtracting(known) {
            try? FileManager.default.removeItem(at: directory.downloads.appending(path: name))
        }
        return finished
    }

    static func names(in directory: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: AccountDirectory.path(of: directory)))
    }
}

private extension Download {
    var stem: String { String(fileName.prefix { $0 != "." }) }

    init(_ row: Row) throws {
        track = try JSONDecoder().decode(Track.self, from: row["track"])
        guard let state = State(rawValue: row["state"]) else { throw UnreadableRow() }
        self.state = state
        fileName = row["fileName"]
        byteCount = row["byteCount"]
        totalByteCount = row["totalByteCount"]
        etag = row["etag"]
        failure = row["failure"]
    }

    static func all(in db: Database) throws -> [Download] {
        try Row.fetchAll(db, sql: "SELECT * FROM download ORDER BY number").map(Download.init)
    }

    static func find(_ track: Track.ID, in db: Database) throws -> Download? {
        try Row.fetchOne(db, sql: "SELECT * FROM download WHERE trackId = ?", arguments: [track.rawValue])
            .map(Download.init)
    }

    func save(in db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO download (trackId, state, fileName, byteCount, totalByteCount, etag, track, failure)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (trackId) DO UPDATE SET
                    state = excluded.state, fileName = excluded.fileName, byteCount = excluded.byteCount,
                    totalByteCount = excluded.totalByteCount, etag = excluded.etag, track = excluded.track,
                    failure = excluded.failure
                """,
            arguments: [
                track.id.rawValue, state.rawValue, fileName, byteCount, totalByteCount, etag,
                try JSONEncoder().encode(track), failure,
            ]
        )
    }
}

// MARK: - Collections

extension AccountStore {
    /// In the order they were added.
    public func collections() async throws -> [Collection] {
        try await database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM collection ORDER BY number").map { row in
                guard let kind = Collection.Kind(rawValue: row["kind"]) else { throw UnreadableRow() }
                return Collection(kind, row["itemId"])
            }
        }
    }

    /// The songs in their order. The same one can be there twice.
    public func members(of collection: Collection) async throws -> [Track.ID] {
        try await database.read { db in
            let ids = try String.fetchAll(
                db,
                sql: """
                    SELECT trackId FROM member WHERE collection = (\(Collection.find)) ORDER BY position
                    """,
                arguments: collection.key
            )
            return ids.map { Track.ID($0) }
        }
    }

    /// Adds a collection, or changes what is in it.
    public func save(_ collection: Collection, members: [Track.ID]) async throws {
        try await database.write { db in
            try db.execute(
                sql: "INSERT INTO collection (kind, itemId) VALUES (?, ?) ON CONFLICT DO NOTHING",
                arguments: collection.key
            )
            guard let number = try Int64.fetchOne(db, sql: Collection.find, arguments: collection.key) else { return }
            try db.execute(sql: "DELETE FROM member WHERE collection = ?", arguments: [number])
            let insert = try db.makeStatement(
                sql: "INSERT INTO member (collection, position, trackId) VALUES (?, ?, ?)"
            )
            for (position, track) in members.enumerated() {
                try insert.execute(arguments: [number, position, track.rawValue])
            }
        }
    }

    /// Its songs stay until `removeDownload(of:)`: another collection may have them too.
    public func remove(_ collection: Collection) async throws {
        try await database.write { db in
            try db.execute(sql: "DELETE FROM collection WHERE kind = ? AND itemId = ?", arguments: collection.key)
        }
    }

    /// Songs that are here, or on their way, and in no collection.
    public func unclaimedDownloads() async throws -> [Track.ID] {
        try await database.read { db in
            let ids = try String.fetchAll(db, sql: """
                SELECT trackId FROM download WHERE trackId NOT IN (SELECT trackId FROM member) ORDER BY number
                """)
            return ids.map { Track.ID($0) }
        }
    }
}

private extension Collection {
    static let find = "SELECT number FROM collection WHERE kind = ? AND itemId = ?"

    var key: StatementArguments { [kind.rawValue, itemId] }
}
