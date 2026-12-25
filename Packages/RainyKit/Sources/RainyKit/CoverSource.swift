import Foundation
import RainyAPI
import RainyStore

/// Finds pictures: on this device for what is downloaded, else on the server.
struct CoverSource: Sendable {
    /// Pixels of the pictures on this device. The lock screen shows none that is larger.
    static let size = 1024

    let client: APIClient
    let store: Task<AccountStore, Never>

    func picture(_ coverArt: String, size: Int) async -> Data? {
        if let file = try? await store.value.cover(coverArt), let picture = await Self.read(file) { return picture }
        return try? await client.cover(coverArt, size: size)
    }

    @concurrent
    private static func read(_ file: URL) async -> Data? { try? Data(contentsOf: file) }
}
