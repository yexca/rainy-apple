import Foundation
import RainyAPI
@testable import KitSupport
@testable import RainyKit
@testable import RainyScreens

extension Account {
    /// An account on a small server that keeps what it stores in `directory`.
    static func signedIn(
        to rainy: FakeRainy, token: String? = "synthetic", directory: URL, engine: StubEngine? = nil
    ) async throws -> Account {
        let account = Account(AccountSession(
            APIClient(try rainy.credential(token: token)), in: MemoryCredentials(), directory: directory,
            engine: engine ?? StubEngine(), controls: StubControls()
        ))
        await account.session.restoring.value
        return account
    }
}

extension URL {
    static var forOneTest: URL { .temporaryDirectory.appending(path: "RainyScreens-\(UUID().uuidString)") }
}
