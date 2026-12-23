import Foundation
import Synchronization

/// Defaults that end with the test. A suite would leave a file in the user's preferences: the system writes an empty
/// one even after the domain was removed.
///
/// `@unchecked Sendable` because `UserDefaults` is, too, and what this class adds is behind a mutex.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private let values = Mutex<[String: Data]>([:])

    override func object(forKey key: String) -> Any? { data(forKey: key) }
    override func data(forKey key: String) -> Data? { values.withLock { $0[key] } }
    override func removeObject(forKey key: String) { values.withLock { $0[key] = nil } }

    override func set(_ value: Any?, forKey key: String) {
        let data = value as? Data
        values.withLock { $0[key] = data }
    }
}
