import RainyModel
import SwiftUI

/// A playlist in a list.
struct PlaylistLabel: View {
    let playlist: Playlist
    @ScaledMetric(relativeTo: .body) private var coverWidth = 52

    var body: some View {
        HStack(spacing: 12) {
            CoverView(cover: playlist.coverArt, width: 52, symbol: "music.note.list", placeholder: .playlist)
                .frame(width: min(coverWidth, 80))
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                SongCount(count: playlist.songCount, duration: playlist.duration)
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
            }
        }
    }
}
