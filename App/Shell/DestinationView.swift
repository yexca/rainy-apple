import RainyScreens
import SwiftUI

struct DestinationView: View {
    let destination: Destination
    /// Where it is open. The same page can be open in several places.
    let place: Place
    @Environment(Navigator.self) private var navigator

    var body: some View {
        switch destination {
        case .section(.albums): AlbumsView(filter: navigator.filter(of: .albums, in: place))
        case .section(.artists): ArtistsView(filter: navigator.filter(of: .artists, in: place))
        case .section(.songs): SongsView(filter: navigator.filter(of: .songs, in: place))
        case .section(.favorites): FavoritesView()
        case .album(let id): AlbumView(id: id)
        case .artist(let id): ArtistView(id: id)
        case .playlist(let id): PlaylistView(model: navigator.playlist(id, in: place))
        }
    }
}
