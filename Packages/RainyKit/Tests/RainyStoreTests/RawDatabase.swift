import Foundation
import SQLite3

/// Changes a database file behind the store's back, while nobody has it open.
func execute(_ sql: String, on file: URL) throws {
    struct Failure: Error { let code: Int32 }
    var database: OpaquePointer?
    defer { sqlite3_close(database) }
    var code = sqlite3_open(file.path(percentEncoded: false), &database)
    if code == SQLITE_OK { code = sqlite3_exec(database, sql, nil, nil, nil) }
    guard code == SQLITE_OK else { throw Failure(code: code) }
}
