import RainyModel
import RainyScreens
import SwiftUI

/// Menu items that lead to the artists of a song or an album.
struct ArtistLinks: View {
    let artists: [ArtistRef]
    /// The artist when the server lists none.
    let fallback: Artist.ID?
    let page: Destination?

    @Environment(\.openPage) private var openPage

    var body: some View {
        let others = artists.filter { page != .artist($0.id) }
        if others.count > 1 {
            ForEach(others, id: \.id) { artist in
                Button("Go to \(artist.name)", systemImage: "music.microphone") { openPage(.artist(artist.id)) }
            }
        } else if let artist = others.first?.id ?? (artists.isEmpty ? fallback : nil), page != .artist(artist) {
            Button("Go to Artist", systemImage: "music.microphone") { openPage(.artist(artist)) }
        }
    }
}
