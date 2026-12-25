import RainyModel
import SwiftUI

struct FavoriteAlbums: View {
    let albums: [Album]

    var body: some View {
        if albums.isEmpty {
            NoFavorites(title: "No Favorite Albums Yet")
        } else {
            ScrollView {
                CoverGrid { ForEach(albums) { AlbumCard(album: $0) } }
                    .pageMargins()
                CompanionRoom()
            }
        }
    }
}
