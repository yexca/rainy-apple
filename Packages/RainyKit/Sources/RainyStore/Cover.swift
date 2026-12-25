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

    /// Removes the covers that nothing on this device has.
    public func removeCovers(except needed: Set<String>) async throws {
        let files = try await database.write { db in
            let unused = try Row.fetchAll(db, sql: "SELECT coverArt, fileName FROM cover")
                .filter { !needed.contains($0["coverArt"]) }
            for cover in unused {
                try db.execute(sql: "DELETE FROM cover WHERE coverArt = ?", arguments: [cover["coverArt"]])
            }
            return unused.map { $0["fileName"] as String }
        }
        for name in files { try? FileManager.default.removeItem(at: directory.covers.appending(path: name)) }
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
