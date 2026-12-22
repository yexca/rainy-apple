import RainyModel

extension Endpoint where Response == [Playlist] {
    /// The user's own playlists and the public ones.
    public static var playlists: Self { Self("playlists") }
}

extension Endpoint where Response == PlaylistDetail {
    public static func playlist(_ id: Playlist.ID) -> Self { Self("playlists", id.rawValue) }
}

/// A playlist holds at most 10,000 tracks.
extension Endpoint where Response == Playlist {
    public static func createPlaylist(
        name: String,
        comment: String = "",
        isPublic: Bool = false,
        tracks: [Track.ID] = []
    ) -> Self {
        let fields = PlaylistFields(name: name, comment: comment, public: isPublic, trackIds: tracks)
        return Self("playlists", method: .post, body: fields)
    }

    /// Changes only what is given.
    public static func updatePlaylist(
        _ id: Playlist.ID,
        name: String? = nil,
        comment: String? = nil,
        isPublic: Bool? = nil
    ) -> Self {
        let fields = PlaylistFields(name: name, comment: comment, public: isPublic, trackIds: nil)
        return Self("playlists", id.rawValue, method: .put, body: fields)
    }

    public static func addTracks(_ tracks: [Track.ID], to playlist: Playlist.ID) -> Self {
        Self("playlists", playlist.rawValue, "tracks", method: .post, body: PlaylistTracks(trackIds: tracks))
    }

    /// Replaces the whole list, to reorder it.
    public static func setTracks(_ tracks: [Track.ID], of playlist: Playlist.ID) -> Self {
        Self("playlists", playlist.rawValue, "tracks", method: .put, body: PlaylistTracks(trackIds: tracks))
    }

    /// Positions count from 0.
    public static func removeTracks(at positions: [Int], from playlist: Playlist.ID) -> Self {
        Self("playlists", playlist.rawValue, "tracks", method: .delete, body: PlaylistPositions(positions: positions))
    }
}

extension Endpoint where Response == Void {
    public static func deletePlaylist(_ id: Playlist.ID) -> Self { Self("playlists", id.rawValue, method: .delete) }
}

private struct PlaylistFields: Encodable {
    let name: String?
    let comment: String?
    let `public`: Bool?
    let trackIds: [Track.ID]?
}

private struct PlaylistTracks: Encodable {
    let trackIds: [Track.ID]
}

private struct PlaylistPositions: Encodable {
    let positions: [Int]
}
