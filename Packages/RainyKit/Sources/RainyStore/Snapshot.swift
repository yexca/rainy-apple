import Foundation
import GRDB

/// An answer of the server as it came, to show when there is no newer one.
public struct Snapshot: Equatable, Sendable {
    public var content: Data
    public var savedAt: Date
}

extension AccountStore {
    /// How much is kept that is not pinned.
    struct SnapshotLimit: Sendable {
        var count = 500
        var bytes = 50 << 20
    }

    /// The last answer to a request.
    /// - Parameter request: Its path and parameters. The server's address is not part of it.
    public func snapshot(of request: String, now: Date = .now) async throws -> Snapshot? {
        let snapshot = try await database.read { db in
            try Row.fetchOne(
                db, sql: "SELECT content, savedAt FROM snapshot WHERE request = ?", arguments: [request]
            ).map { Snapshot(content: $0["content"], savedAt: Date(millisecondsSince1970: $0["savedAt"])) }
        }
        guard let snapshot else { return nil }
        // It only decides which ones go first. Reading also works with a full disk.
        try? await database.write { db in
            try db.execute(
                sql: "UPDATE snapshot SET usedAt = ? WHERE request = ?",
                arguments: [now.millisecondsSince1970, request]
            )
        }
        return snapshot
    }

    /// Keeps an answer. When there are too many, those go that nobody looked at for the longest time.
    /// - Parameter isPinned: Keeps it however many there are, because it belongs to something that was downloaded. One
    ///   that was pinned before stays so.
    public func saveSnapshot(
        _ content: Data, of request: String, isPinned: Bool = false, now: Date = .now
    ) async throws {
        try await saveSnapshot(content, of: request, isPinned: isPinned, now: now, limit: SnapshotLimit())
    }

    func saveSnapshot(
        _ content: Data, of request: String, isPinned: Bool = false, now: Date, limit: SnapshotLimit
    ) async throws {
        try await database.write { db in
            let time = now.millisecondsSince1970
            try db.execute(
                sql: """
                    INSERT INTO snapshot (request, content, savedAt, usedAt, isPinned) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT (request) DO UPDATE SET
                        content = excluded.content, savedAt = excluded.savedAt, usedAt = excluded.usedAt,
                        isPinned = isPinned OR excluded.isPinned
                    """,
                arguments: [request, content, time, time, isPinned]
            )
            if isPinned { return }
            try db.execute(
                sql: """
                    DELETE FROM snapshot WHERE request IN (
                        SELECT request FROM (
                            SELECT request, ROW_NUMBER() OVER latest AS count, SUM(LENGTH(content)) OVER latest AS bytes
                            FROM snapshot WHERE NOT isPinned
                            WINDOW latest AS (ORDER BY usedAt DESC, rowid DESC)
                        ) WHERE count > ? OR bytes > ?
                    )
                    """,
                arguments: [limit.count, limit.bytes]
            )
        }
    }

    /// - Parameter date: Removes only the answer that was saved then, and no newer one.
    public func removeSnapshot(of request: String, savedAt date: Date? = nil) async throws {
        try await database.write { db in
            try db.execute(
                sql: "DELETE FROM snapshot WHERE request = ? AND savedAt = IFNULL(?, savedAt)",
                arguments: [request, date?.millisecondsSince1970]
            )
        }
    }

    /// A pinned answer stays, however many there are. It belongs to something that was downloaded.
    public func setSnapshotPinned(_ isPinned: Bool, of request: String) async throws {
        try await database.write { db in
            try db.execute(
                sql: "UPDATE snapshot SET isPinned = ? WHERE request = ?", arguments: [isPinned, request]
            )
        }
    }
}
