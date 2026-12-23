import RainyModel
import RainyScreens
import SwiftUI

struct FavoriteArtists: View {
    let artists: [Artist]

    var body: some View {
        if artists.isEmpty {
            NoFavorites(title: "No Favorite Artists Yet")
        } else {
            List(artists) { artist in
                NavigationLink(value: Destination.artist(artist.id)) { ArtistLabel(artist: artist) }
                    .contextMenu {
                        CollectionActions(collection: .artist(artist.id))
                        StarButton(item: artist)
                    }
            }
            .pageList()
        }
    }
}
