import Observation
import RainyScreens

/// Songs that wait for the listener to choose their playlist.
@Observable
final class PlaylistRequest {
    var songs: SongsToAdd?
}
