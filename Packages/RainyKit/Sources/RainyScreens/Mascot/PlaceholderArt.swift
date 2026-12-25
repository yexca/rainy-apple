import RainyModel
import RainyPlayer

/// The picture of the mascot that stands in for one that is not there.
public enum PlaceholderArt: Hashable, Sendable {
    /// 0, 1, or 2.
    case cover(Int)
    case artist, playlist, station

    /// There are three covers, so that a page of albums without any does not repeat one picture. The same text has the
    /// same cover everywhere, also in the web app: both count its code points in 32 bits.
    public static func cover(for title: String) -> Self {
        let hash = title.unicodeScalars.reduce(UInt32(0)) { $0 &* 31 &+ $1.value }
        return .cover(Int(hash % 3))
    }
}

extension Album {
    public var placeholder: PlaceholderArt { .cover(for: name) }
}

extension Track {
    /// That of its album, because a song has the album's picture. Only a song without an album goes by its own title.
    public var placeholder: PlaceholderArt { .cover(for: album.isEmpty ? title : album) }
}

extension Play {
    /// Like that of the song, which can be gone.
    public var placeholder: PlaceholderArt { .cover(for: album.isEmpty ? title : album) }
}

extension ListeningReport.TopEntry {
    /// That of a song.
    public var placeholder: PlaceholderArt { track?.placeholder ?? .cover(for: name) }
}

extension QueueEntry {
    public var placeholder: PlaceholderArt { track?.placeholder ?? .station }
}
