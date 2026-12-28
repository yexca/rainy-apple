import Observation
import RainyScreens

/// The song that a menu wants to share.
@Observable
final class ShareRequest {
    var song: SongToShare?
}
