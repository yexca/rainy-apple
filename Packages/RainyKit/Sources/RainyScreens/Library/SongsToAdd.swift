import Foundation
import RainyAPI
import RainyModel

/// What the listener wants to put into a playlist.
public struct SongsToAdd: Identifiable, Hashable, Sendable {
    private enum Source: Hashable, Sendable {
        case tracks([Track])
        case collection(SongCollection)
    }

    public let id = UUID()
    private let source: Source

    public init(_ tracks: [Track]) { source = .tracks(tracks) }
    public init(_ collection: SongCollection) { source = .collection(collection) }

    @MainActor
    func tracks(from account: Account) async throws(APIError) -> [Track] {
        switch source {
        case .tracks(let tracks): tracks
        case .collection(let collection): try await collection.tracks(from: account)
        }
    }
}
