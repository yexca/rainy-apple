import Observation
import RainyModel

/// The question whether to delete a playlist.
@MainActor @Observable
public final class PlaylistDeletion {
    public var isAsking = false
    /// What the question is about. It stays when the question closes, which still shows the name meanwhile.
    public private(set) var playlist: Playlist?

    public func ask(about playlist: Playlist) {
        self.playlist = playlist
        isAsking = true
    }
}
