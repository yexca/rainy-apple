import Foundation
import RainyAPI
@testable import KitSupport
@testable import RainyKit
@testable import RainyScreens

extension Account {
    /// An account on a small server. What it stores is in the test's directory: a new one, or the one from last time.
    static func signedIn(
        to rainy: FakeRainy, token: String? = "synthetic", in directory: URL? = nil, engine: StubEngine? = nil,
        time: ManualTime? = nil
    ) async throws -> Account {
        let directory = directory ?? TestDirectory.url.appending(path: UUID().uuidString)
        let account = Account(AccountSession(
            APIClient(try rainy.credential(token: token)), in: MemoryCredentials(), directory: directory,
            archive: TestDirectory.archive(in: directory), openStore: TestDirectory.openStore,
            engine: engine ?? StubEngine(), controls: StubControls(), now: { time?.now ?? .now },
            sleep: { if let time { try await time.sleep($0) } else { try await Task.sleep(for: $0) } }
        ))
        await account.session.restoring.value
        return account
    }
}
