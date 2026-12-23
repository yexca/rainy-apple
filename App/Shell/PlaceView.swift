import RainyScreens
import SwiftUI

struct PlaceView: View {
    let place: Place
    @Environment(Navigator.self) private var navigator

    var body: some View {
        switch place {
        case .home: HomeView(model: navigator.home)
        case .library: LibraryView()
        case .section(let section): DestinationView(destination: .section(section), place: place)
        case .playlists: PlaylistsView()
        case .playlist(let id): DestinationView(destination: .playlist(id), place: place)
        case .search: SearchView()
        }
    }
}
