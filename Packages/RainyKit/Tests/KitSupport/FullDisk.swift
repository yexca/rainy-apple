@testable import RainyStore

extension AccountStore {
    /// From now on every write to the changes fails, as on a full disk. They can still be read.
    func fill() async throws {
        try await database.write { database in
            for event in ["INSERT", "UPDATE", "DELETE"] {
                try database.execute(sql: """
                    CREATE TRIGGER full\(event) BEFORE \(event) ON change
                    BEGIN SELECT RAISE(ABORT, 'full'); END
                    """)
            }
        }
    }

    func makeRoom() async throws {
        try await database.write { database in
            for event in ["INSERT", "UPDATE", "DELETE"] { try database.execute(sql: "DROP TRIGGER full\(event)") }
        }
    }
}
