import RainyModel
import RainyScreens
import SwiftUI

struct FavoriteArtists: View {
    let artists: [Artist]

    var body: some View {
        if artists.isEmpty {
            NoFavorites(title: "No Favorite Artists Yet")
        } else {
            PageList {
                ForEach(artists) { ArtistRow(artist: $0) }
                CompanionRoom()
            }
        }
    }
}
