import RainyScreens
import SwiftUI

struct DestinationView: View {
    let destination: Destination

    var body: some View {
        switch destination {
        case .section(.albums): AlbumsView()
        case .section(.artists): ArtistsView()
        case .section(.songs): SongsView()
        case .section(.favorites): FavoritesView()
        case .album(let id): AlbumView(id: id)
        case .artist(let id): ArtistView(id: id)
        case .playlist(let id): PlaylistView(id: id)
        }
    }
}
