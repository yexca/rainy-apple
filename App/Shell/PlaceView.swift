import RainyScreens
import SwiftUI

struct PlaceView: View {
    let place: Place

    var body: some View {
        switch place {
        case .home: HomeView()
        case .library: LibraryView()
        case .section(let section): DestinationView(destination: .section(section), place: place)
        case .playlists: PlaylistsView()
        case .playlist(let id): DestinationView(destination: .playlist(id), place: place)
        case .search: SearchView()
        }
    }
}
