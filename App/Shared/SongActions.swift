import RainyModel
import RainyScreens
import SwiftUI

/// What can be done with a song, for its menus.
struct SongActions: View {
    let track: Track
    /// The page the menu is on. It does not lead to itself.
    var page: Destination?

    @Environment(Account.self) private var account
    @Environment(\.openPage) private var openPage
    @Environment(PlaylistRequest.self) private var request

    var body: some View {
        if !track.missing {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { account.playNext([track]) }
            Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
                account.addToQueue([track])
            }
        }
        if !account.isReadOnly {
            Button("Add to Playlist…", systemImage: "text.badge.plus") { request.songs = SongsToAdd([track]) }
            StarButton(item: track)
        }
        Divider()
        if let album = track.albumId, page != .album(album) {
            Button("Go to Album", systemImage: "square.stack") { openPage(.album(album)) }
        }
        ArtistLinks(artists: track.artists, fallback: track.artistId, page: page)
    }
}
