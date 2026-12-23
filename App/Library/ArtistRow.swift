import RainyModel
import RainyScreens
import SwiftUI

/// Leads to the page of an artist.
struct ArtistRow: View {
    let artist: Artist

    var body: some View {
        NavigationLink(value: Destination.artist(artist.id)) { ArtistLabel(artist: artist) }
            .contextMenu {
                if let songs = artist.songs { CollectionActions(collection: songs) }
                StarButton(item: artist)
            }
    }
}
