import RainyModel
import RainyScreens
import SwiftUI

/// The artist of an album as a link, or a menu when there are several.
struct AlbumArtists: View {
    let album: Album
    @Environment(\.openPage) private var openPage

    var body: some View {
        if album.artists.count > 1 {
            Menu(album.artist) {
                ArtistLinks(artists: album.artists, fallback: album.artistId, page: nil)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
        } else if let artist = album.artists.first?.id ?? album.artistId {
            Button(album.artist) { openPage(.artist(artist)) }
                .buttonStyle(.borderless)
        } else {
            Text(album.artist)
        }
    }
}
