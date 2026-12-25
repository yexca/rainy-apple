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
        case .section(.favorites): FavoritesView(model: navigator.favorites(in: place))
        case .section(.downloads): DownloadsView()
        case .section(.listening): ListeningView(model: navigator.listening(in: place))
        case .section(.radio): RadioView(model: navigator.radio(in: place))
        case .album(let id): AlbumView(id: id)
        case .artist(let id): ArtistView(id: id)
        case .download(let target): DownloadedCollectionView(target: target)
        case .mix(let kind): MixView(kind: kind, model: navigator.home)
        case .recap(let month): ListeningView(model: navigator.recap(of: month, in: place))
        case .playlist(let id): PlaylistView(model: navigator.playlist(id, in: place))
        }
    }
}
