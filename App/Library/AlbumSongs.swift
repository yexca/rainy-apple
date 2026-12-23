import RainyModel
import RainyScreens
import SwiftUI

/// The content of an album's page.
struct AlbumSongs: View {
    let detail: AlbumDetail
    @Environment(Account.self) private var account

    var body: some View {
        List {
            header
                .listRowSeparator(.hidden)
            DiscSections(tracks: detail.tracks) { track in
                SongRow(
                    track: track, lead: .number(track.trackNumber), page: .album(detail.album.id),
                    artist: detail.album.artist
                ) {
                    account.play(detail.tracks, from: detail.tracks.firstIndex { $0.id == track.id })
                }
            }
        }
        .pageList()
    }

    private var header: some View {
        CollectionHeader(cover: detail.album.coverArt, symbol: "square.stack", title: detail.album.name) {
            AlbumArtists(album: detail.album)
                .font(.title3)
            HStack(spacing: 6) {
                if detail.album.year > 0 {
                    Text(verbatim: String(detail.album.year))
                    Text(verbatim: "·").accessibilityHidden(true)
                }
                SongCount(count: detail.tracks.count, duration: detail.album.duration)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        } buttons: {
            PlayButtons { account.play(detail.tracks, shuffled: $0) }
        }
        .padding(.vertical, 8)
    }
}
