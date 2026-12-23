import RainyAPI
import RainyModel

/// Songs that are played as a whole.
public enum SongCollection: Hashable, Sendable {
    case album(Album.ID)
    case artist(Artist.ID)
    case playlist(Playlist.ID)
    case starred
    /// Random songs of the whole library.
    case library
    /// Songs that are there already.
    case songs([Track])
}

extension Artist {
    /// All songs of the artist; nil for somebody who only presents programs and has none.
    public var songs: SongCollection? { songCount > 0 ? .artist(id) : nil }
}

extension SongCollection {
    /// How many songs are queued at once.
    static let limit = 1000

    @MainActor
    func tracks(from account: Account) async throws(APIError) -> [Track] {
        switch self {
        case .album(let id):
            let detail = try await account.send(.album(id))
            return detail.album.program ? Show(detail.tracks).episodes : detail.tracks
        case .playlist(let id): return try await account.send(.playlist(id)).tracks
        case .artist(let id):
            let query = TrackQuery(sort: .album, artistId: id)
            return try await account.send(.tracks(query, limit: Self.limit)).items
        case .starred:
            let query = TrackQuery(sort: .starred, order: .descending, starred: true)
            return try await account.send(.tracks(query, limit: Self.limit)).items
        case .library: return try await account.send(.randomTracks(size: 300))
        case .songs(let tracks): return tracks
        }
    }
}
