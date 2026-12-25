import RainyModel
import SwiftUI

/// An artist in a list.
struct ArtistLabel: View {
    let artist: Artist
    @ScaledMetric(relativeTo: .body) private var pictureWidth = 44

    var body: some View {
        HStack(spacing: 12) {
            CoverView(
                cover: artist.coverArt, width: 44, cornerRadius: 100, symbol: "music.microphone", placeholder: .artist
            )
            .frame(width: min(pictureWidth, 72))
            VStack(alignment: .leading, spacing: 2) {
                Text(artist.name)
                if artist.albumCount > 0 {
                    Text("\(artist.albumCount) albums")
                        .font(.subheadline)
                        .foregroundStyle(.quiet)
                }
            }
        }
    }
}
