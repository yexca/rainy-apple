import Foundation
import GRDB
import RainyModel
import Synchronization

/// What this device keeps for one account beyond the queue: a database and the files it knows. The rules are in
/// `docs/offline.md`.
///
/// Only one of these is open for a directory. Every method may be called from anywhere and throws after `close()`.
public final class AccountStore: Sendable {
    /// False when the database could not be opened. Everything works and is gone when the app ends, and there are no
    /// files.
    public let isLasting: Bool

    let database: DatabaseQueue
    let directory: AccountDirectory
    /// The files of the downloads that can be played, for whoever cannot wait for the database.
    let files: Mutex<[Track.ID: URL]>

    private init(
        _ database: DatabaseQueue, in directory: AccountDirectory, isLasting: Bool, files: [Track.ID: URL]
    ) {
        self.database = database
        self.directory = directory
        self.isLasting = isLasting
        self.files = Mutex(files)
    }

    // MARK: Opening

    /// Opens what is kept in a directory, and creates what is not there yet.
    /// - Parameter patience: How long to wait for somebody else who has it open.
    @concurrent
    public static func open(in directory: URL, patience: Duration = .seconds(2)) async -> AccountStore {
        await open(in: directory, patience: patience, schema: SchemaStep.all)
    }

    @concurrent
    static func open(in directory: URL, patience: Duration = .zero, schema: [SchemaStep]) async -> AccountStore {
        let directory = AccountDirectory(url: directory)
        do {
            try directory.prepare()
            do {
                return try await openFile(in: directory, patience: patience, schema: schema)
            } catch where saysFileIsBroken(error) {
                try directory.setDatabaseAside()
                return try await openFile(in: directory, patience: patience, schema: schema)
            }
        } catch {
            return temporary(for: directory, schema: schema)
        }
    }

    private static func openFile(
        in directory: AccountDirectory, patience: Duration, schema: [SchemaStep]
    ) async throws -> AccountStore {
        let deadline = ContinuousClock.now + patience
        while true {
            do {
                return try openFile(in: directory, schema: schema)
            } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
                guard ContinuousClock.now < deadline else { throw error }
                try await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private static func openFile(in directory: AccountDirectory, schema: [SchemaStep]) throws -> AccountStore {
        var configuration = Configuration()
        // The first one who opens the file has it until it is closed, also when another process asks. Two that send the
        // same changes would count plays twice.
        configuration.prepareDatabase { try $0.execute(sql: "PRAGMA locking_mode = EXCLUSIVE") }
        let database = try DatabaseQueue(
            path: AccountDirectory.path(of: directory.database), configuration: configuration
        )
        do {
            // Takes the lock and writes nothing.
            try database.inDatabase { try $0.execute(sql: "BEGIN EXCLUSIVE; COMMIT") }
            let migrator = migrator(for: schema)
            if try database.read(migrator.hasBeenSuperseded) { throw NewerDatabase() }
            try migrator.migrate(database)
            let files = try database.write { db in
                // What nobody can read is noticed now, when there is still a way out.
                _ = try Change.all(in: db)
                try reconcileCovers(in: directory, db)
                return try reconcileDownloads(in: directory, db)
            }
            return AccountStore(database, in: directory, isLasting: true, files: files)
        } catch {
            // Lets go of the lock now, and not when the last reference happens to go away.
            try? database.close()
            throw error
        }
    }

    static func temporary(for directory: AccountDirectory, schema: [SchemaStep] = SchemaStep.all) -> AccountStore {
        do {
            let database = try DatabaseQueue()
            try migrator(for: schema).migrate(database)
            return AccountStore(database, in: directory, isLasting: false, files: [:])
        } catch {
            // It needs a few kilobytes of memory and nothing else.
            fatalError("SQLite cannot be used: \(error)")
        }
    }

    private static func migrator(for schema: [SchemaStep]) -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        for step in schema { migrator.registerMigration(step.name) { try $0.execute(sql: step.sql) } }
        return migrator
    }

    /// A newer version of the app wrote it, and it will be there again.
    private struct NewerDatabase: Error {}

    /// Whether another file would do better. A full disk, or somebody who has the file open, says nothing about what is
    /// in it.
    private static func saysFileIsBroken(_ error: any Error) -> Bool {
        switch error {
        case let error as DatabaseError:
            switch error.resultCode {
            case .SQLITE_BUSY, .SQLITE_LOCKED, .SQLITE_FULL, .SQLITE_IOERR, .SQLITE_CANTOPEN, .SQLITE_PERM,
                 .SQLITE_AUTH, .SQLITE_READONLY, .SQLITE_NOMEM, .SQLITE_INTERRUPT: false
            default: true
            }
        case is RowDecodingError, is DecodingError, is UnreadableRow: true
        default: false
        }
    }

    // MARK: Closing

    /// Returns when nothing is written any more and somebody else can open the directory.
    @concurrent
    public func close() async {
        files.withLock { $0 = [:] }
        // It only fails while a statement is running, and those end before this has its turn.
        try? database.close()
    }

    /// Lets `finishRemovals(in:)` remove the directory when the app ends before `remove()`. Until then it can be used.
    public func markForRemoval() { directory.markForRemoval() }

    /// Closes, and removes the directory with everything in it, also what others keep there.
    @concurrent
    public func remove() async {
        await close()
        directory.remove()
    }

    /// Removes the directories that nobody wants any more and that `remove()` did not get to, or not to the end of.
    /// - Parameter storage: Where the directories of the accounts are.
    @concurrent
    public static func finishRemovals(in storage: URL) async {
        AccountDirectory.finishRemovals(in: storage)
    }
}

/// A row holds what no version of the app writes.
struct UnreadableRow: Error {}

/// There is no place for files, because the store is not lasting.
struct NoFiles: Error {}
