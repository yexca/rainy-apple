import RainyScreens
import SwiftUI

struct PlaceView: View {
    let place: Place

    var body: some View {
        switch place {
        case .home: HomeView()
        case .library: LibraryView()
        case .section(let section): DestinationView(destination: .section(section))
        case .playlists: PlaylistsView()
        case .playlist(let id): PlaylistView(id: id)
        case .search: SearchView()
        }
    }
}
