/// The tables, as one step after the other. A database that already has some of the steps gets the rest, so a step that
/// was released never changes: what comes later is a new one.
struct SchemaStep: Sendable {
    let name: String
    let sql: String

    static let all = [SchemaStep(name: "1", sql: first)]

    // Times are milliseconds since 1970, as in the server's answers. Ids of the server are any text. What is long comes
    // last in a table whose other columns are looked through, because SQLite reads a row from its start.
    private static let first = """
        CREATE TABLE download (
            trackId TEXT NOT NULL UNIQUE,
            state TEXT NOT NULL,
            fileName TEXT NOT NULL UNIQUE,
            previousFileName TEXT,
            byteCount INTEGER NOT NULL,
            totalByteCount INTEGER,
            etag TEXT,
            track BLOB NOT NULL,
            hasDetails INTEGER NOT NULL,
            failure TEXT,
            number INTEGER PRIMARY KEY
        );
        CREATE TABLE position (
            trackId TEXT NOT NULL PRIMARY KEY REFERENCES download (trackId) ON DELETE CASCADE,
            milliseconds INTEGER
        );
        CREATE TABLE collection (
            kind TEXT NOT NULL,
            itemId TEXT NOT NULL,
            item BLOB,
            checkedAt INTEGER,
            isStopped INTEGER NOT NULL,
            isGone INTEGER NOT NULL,
            number INTEGER PRIMARY KEY,
            UNIQUE (kind, itemId)
        );
        CREATE TABLE member (
            collection INTEGER NOT NULL REFERENCES collection ON DELETE CASCADE,
            position INTEGER NOT NULL,
            trackId TEXT NOT NULL,
            PRIMARY KEY (collection, position)
        ) WITHOUT ROWID;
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
            savedAt INTEGER NOT NULL,
            usedAt INTEGER NOT NULL,
            isPinned INTEGER NOT NULL DEFAULT 0,
            content BLOB NOT NULL
        );
        CREATE TABLE cover (
            coverArt TEXT NOT NULL PRIMARY KEY,
            fileName TEXT NOT NULL UNIQUE
        );
        """
}
