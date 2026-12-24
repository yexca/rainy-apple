import Foundation
import GRDB

/// Covers of what was downloaded. Those of everything else are in the cache of the requests.
extension AccountStore {
    /// - Parameter coverArt: The server's id of the picture, which changes with it.
    public func cover(_ coverArt: String) async throws -> URL? {
        try await database.read { try Self.fileName(of: coverArt, in: $0) }
            .map { directory.covers.appending(path: $0) }
    }

    public func saveCover(_ picture: Data, as coverArt: String) async throws {
        guard isLasting else { throw NoFiles() }
        let name = UUID().uuidString
        try picture.write(to: directory.covers.appending(path: name), options: .atomic)
        let old = try await database.write { db in
            let old = try Self.fileName(of: coverArt, in: db)
            try db.execute(
                sql: """
                    INSERT INTO cover (coverArt, fileName) VALUES (?, ?)
                    ON CONFLICT (coverArt) DO UPDATE SET fileName = excluded.fileName
                    """,
                arguments: [coverArt, name]
            )
            return old
        }
        if let old { try? FileManager.default.removeItem(at: directory.covers.appending(path: old)) }
    }

    public func removeCover(_ coverArt: String) async throws {
        guard let file = try await cover(coverArt) else { return }
        try await database.write { db in
            try db.execute(sql: "DELETE FROM cover WHERE coverArt = ?", arguments: [coverArt])
        }
        try? FileManager.default.removeItem(at: file)
    }

    private static func fileName(of coverArt: String, in db: Database) throws -> String? {
        try String.fetchOne(db, sql: "SELECT fileName FROM cover WHERE coverArt = ?", arguments: [coverArt])
    }

    /// As with the downloads: a picture without its file is loaded again, and a file nobody knows goes.
    static func reconcileCovers(in directory: AccountDirectory, _ db: Database) throws {
        let present = try names(in: directory.covers)
        let known = Set(try String.fetchAll(db, sql: "SELECT fileName FROM cover"))
        for name in known.subtracting(present) {
            try db.execute(sql: "DELETE FROM cover WHERE fileName = ?", arguments: [name])
        }
        for name in present.subtracting(known) {
            try? FileManager.default.removeItem(at: directory.covers.appending(path: name))
        }
    }
}
