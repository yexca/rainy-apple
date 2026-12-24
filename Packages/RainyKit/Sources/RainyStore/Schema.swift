/// The tables, as one step after the other. A database that already has some of the steps gets the rest, so a step that
/// was released never changes: what comes later is a new one.
struct SchemaStep: Sendable {
    let name: String
    let sql: String

    static let all = [SchemaStep(name: "1", sql: first)]

    // Times are milliseconds since 1970, as in the server's answers. Ids of the server are any text.
    private static let first = """
        CREATE TABLE download (
            trackId TEXT NOT NULL UNIQUE,
            state TEXT NOT NULL,
            fileName TEXT NOT NULL UNIQUE,
            byteCount INTEGER NOT NULL,
            totalByteCount INTEGER,
            etag TEXT,
            track BLOB NOT NULL,
            failure TEXT,
            number INTEGER PRIMARY KEY
        );
        CREATE TABLE collection (
            kind TEXT NOT NULL,
            itemId TEXT NOT NULL,
            number INTEGER PRIMARY KEY,
            UNIQUE (kind, itemId)
        );
        CREATE TABLE member (
            collection INTEGER NOT NULL REFERENCES collection ON DELETE CASCADE,
            position INTEGER NOT NULL,
            trackId TEXT NOT NULL,
            PRIMARY KEY (collection, position)
        ) WITHOUT ROWID;
        CREATE INDEX memberByTrack ON member (trackId);
        CREATE TABLE change (
            id TEXT NOT NULL UNIQUE,
            kind TEXT NOT NULL,
            object TEXT NOT NULL,
            value INTEGER,
            occurredAt INTEGER NOT NULL,
            attemptedAt INTEGER,
            number INTEGER PRIMARY KEY
        );
        CREATE TABLE snapshot (
            request TEXT NOT NULL PRIMARY KEY,
            content BLOB NOT NULL,
            savedAt INTEGER NOT NULL,
            usedAt INTEGER NOT NULL,
            isPinned INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE cover (
            coverArt TEXT NOT NULL PRIMARY KEY,
            fileName TEXT NOT NULL UNIQUE
        );
        """
}
