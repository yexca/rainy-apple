import RainyModel

/// One place of a playlist.
///
/// A playlist can have the same song twice, so the song alone does not tell which row is meant. The id also counts how
/// often the song came before. It stays when other songs are moved or removed: a menu that is open belongs to the same
/// song after the list was loaded again.
public struct PlaylistRow: Identifiable, Equatable, Sendable {
    public struct ID: Hashable, Sendable {
        let track: Track.ID
        let occurrence: Int
    }

    public let id: ID
    public let track: Track
}

extension PlaylistDetail {
    var rows: [PlaylistRow] {
        var occurrences: [Track.ID: Int] = [:]
        return tracks.map { track in
            let occurrence = occurrences[track.id, default: 0]
            occurrences[track.id] = occurrence + 1
            return PlaylistRow(id: PlaylistRow.ID(track: track.id, occurrence: occurrence), track: track)
        }
    }
}
