import Foundation
import GRDB
import RainyModel

/// Something the listener did that the server has to be told.
public struct Change: Identifiable, Equatable, Sendable {
    public enum Content: Hashable, Sendable {
        case play(Track.ID)
        /// `type` is the server's name for the kind of item.
        case star(type: String, id: String, isOn: Bool)
        /// Where the listener stopped in an episode; nil when they are done with it.
        case position(Track.ID, milliseconds: Int64?)
    }

    public let id: UUID
    public let content: Content
    /// For a play, when it began.
    public let occurredAt: Date
    /// When it was sent last. Whether it arrived is not known.
    public var attemptedAt: Date?

    public init(_ content: Content, at date: Date) {
        id = UUID()
        self.content = content
        occurredAt = date
    }

    /// Whether the other one does not matter any more. Every play counts; of the rest, only how it is in the end.
    public func replaces(_ other: Change) -> Bool {
        if case .play = content { return false }
        return content.kind == other.content.kind && content.object == other.content.object
    }
}

extension AccountStore {
    /// What the server does not know yet, in the order it happened.
    public func changes() async throws -> [Change] { try await database.read(Change.all) }

    /// Keeps a change in the place of those it replaces. A position stays known after the server has it.
    public func add(_ change: Change) async throws {
        try await database.write { db in
            if case .position(let track, let milliseconds) = change.content {
                try Self.savePosition(milliseconds, in: track, db)
            }
            if case .play = change.content {} else {
                try db.execute(
                    sql: "DELETE FROM change WHERE kind = ? AND object = ?",
                    arguments: [change.content.kind, change.content.object]
                )
            }
            try db.execute(
                sql: "INSERT INTO change (id, kind, object, value, occurredAt, attemptedAt) VALUES (?, ?, ?, ?, ?, ?)",
                arguments: [
                    change.id.uuidString, change.content.kind, change.content.object, change.content.value,
                    change.occurredAt.millisecondsSince1970, change.attemptedAt?.millisecondsSince1970,
                ]
            )
        }
    }

    /// Remembers that a change is about to be sent.
    public func noteAttempt(of change: Change.ID, at date: Date) async throws {
        try await database.write { db in
            try db.execute(
                sql: "UPDATE change SET attemptedAt = ? WHERE id = ?",
                arguments: [date.millisecondsSince1970, change.uuidString]
            )
        }
    }

    /// Removes a change, and older ones of the same item: a full disk may have kept `add(_:)` from replacing them.
    /// - Parameter newer: A later change of the same item. It stays.
    public func remove(_ change: Change, keeping newer: Change.ID? = nil) async throws {
        try await database.write { db in
            if case .play = change.content {
                try db.execute(sql: "DELETE FROM change WHERE id = ?", arguments: [change.id.uuidString])
            } else {
                try db.execute(
                    sql: "DELETE FROM change WHERE kind = ? AND object = ? AND id IS NOT ?",
                    arguments: [change.content.kind, change.content.object, newer?.uuidString]
                )
            }
        }
    }
}

extension Change {
    static func all(in db: Database) throws -> [Change] {
        try Row.fetchAll(db, sql: "SELECT * FROM change ORDER BY number").map(Change.init)
    }

    private init(_ row: Row) throws {
        guard let id = UUID(uuidString: row["id"]),
              let content = Content(kind: row["kind"], row["object"], row["value"])
        else { throw UnreadableRow() }
        self.id = id
        self.content = content
        occurredAt = Date(millisecondsSince1970: row["occurredAt"])
        attemptedAt = (row["attemptedAt"] as Int64?).map(Date.init(millisecondsSince1970:))
    }
}

private extension Change.Content {
    static let star = "star."

    /// `play`, `position`, `star.album`, and so on.
    var kind: String {
        switch self {
        case .play: "play"
        case .star(let type, _, _): Self.star + type
        case .position: "position"
        }
    }

    var object: String {
        switch self {
        case .play(let track), .position(let track, _): track.rawValue
        case .star(_, let id, _): id
        }
    }

    var value: Int64? {
        switch self {
        case .play: nil
        case .star(_, _, let isOn): isOn ? 1 : 0
        case .position(_, let milliseconds): milliseconds
        }
    }

    init?(kind: String, _ object: String, _ value: Int64?) {
        switch kind {
        case "play": self = .play(Track.ID(object))
        case "position": self = .position(Track.ID(object), milliseconds: value)
        case _ where kind.hasPrefix(Self.star):
            guard let value else { return nil }
            self = .star(type: String(kind.dropFirst(Self.star.count)), id: object, isOn: value != 0)
        default: return nil
        }
    }
}
