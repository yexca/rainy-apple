import RainyModel
import RainyScreens
import SwiftUI

/// The content of a playlist's page.
struct PlaylistSongs: View {
    let detail: PlaylistDetail
    @Environment(Account.self) private var account

    private var playlist: Playlist { detail.playlist }

    var body: some View {
        List {
            header
                .listRowSeparator(.hidden)
            if detail.tracks.isEmpty {
                ContentUnavailableView(
                    "This Playlist Is Empty", systemImage: "music.note.list",
                    description: Text("Use “Add to Playlist” on any song or album to fill it.")
                )
                .listRowSeparator(.hidden)
            }
            // A playlist can have the same song twice, so a row is its place.
            ForEach(Array(detail.tracks.enumerated()), id: \.offset) { index, track in
                SongRow(track: track, page: .playlist(playlist.id)) { account.play(detail.tracks, from: index) }
            }
        }
        .pageList()
    }

    private var header: some View {
        CollectionHeader(cover: playlist.coverArt, symbol: "music.note.list", title: playlist.name) {
            Group {
                if !playlist.comment.isEmpty { Text(playlist.comment) }
                if playlist.ownerId != account.credential.userId, !playlist.ownerName.isEmpty {
                    Text("By \(playlist.ownerName)")
                }
                SongCount(count: detail.tracks.count, duration: playlist.duration)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        } buttons: {
            if !detail.tracks.isEmpty {
                PlayButtons { account.play(detail.tracks, shuffled: $0) }
            }
        }
        .padding(.vertical, 8)
    }
}
