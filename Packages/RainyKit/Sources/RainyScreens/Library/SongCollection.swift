import RainyAPI
import RainyKit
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

    /// What the server has.
    @MainActor
    func tracks(from account: Account) async throws(APIError) -> [Track] {
        switch self {
        case .album(let id):
            return try await account.send(.album(id)).tracksToPlay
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

    /// The songs to play: while the server is away, those that this device knows of.
    @MainActor
    func tracksToPlay(from account: Account) async throws(APIError) -> [Track] {
        // An answer that does not come takes long, and what is not here could not play anyway.
        if account.player.isOffline, let known = await knownTracks(of: account) { return known }
        do {
            return try await tracks(from: account)
        } catch {
            guard !error.isRefusal, !error.isSignedOut, error != .canceled,
                  let known = await knownTracks(of: account) else { throw error }
            return known
        }
    }

    /// What is downloaded, or else what the server said last. nil when this device knows nothing.
    @MainActor
    private func knownTracks(of account: Account) async -> [Track]? {
        let session = account.session
        func downloaded(_ target: DownloadTarget) -> [Track]? {
            let tracks = account.downloadedTracks(of: target)
            return tracks.isEmpty ? nil : tracks
        }
        switch self {
        case .album(let id):
            if let tracks = downloaded(.album(id)) { return tracks }
            return await session.lastAnswer(to: .album(id))?.tracksToPlay
        case .playlist(let id):
            if let tracks = downloaded(.playlist(id)) { return tracks }
            return await session.lastAnswer(to: .playlist(id))?.tracks
        case .starred:
            if let tracks = downloaded(.favorites) { return tracks }
            return await session.lastAnswer(to: .starred)?.tracks
        case .artist(let id):
            let tracks = session.downloads.finishedTracks.filter { $0.isBy(id) }
            return tracks.isEmpty ? nil : tracks
        case .library:
            let tracks = session.downloads.finishedTracks.filter { !$0.program }
            return tracks.isEmpty ? nil : tracks
        case .songs(let tracks): return tracks
        }
    }
}

private extension AlbumDetail {
    var tracksToPlay: [Track] { album.program ? Show(tracks).episodes : tracks }
}

private extension Track {
    func isBy(_ artist: Artist.ID) -> Bool {
        artistId == artist || albumArtistId == artist || (artists + albumArtists).contains { $0.id == artist }
    }
}
