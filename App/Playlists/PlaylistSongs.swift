import RainyModel
import RainyScreens
import SwiftUI

/// The content of a playlist's page.
struct PlaylistSongs: View {
    let playlist: Playlist
    let rows: [PlaylistRow]
    /// nil where the listener may not change the playlist.
    let remove: ((PlaylistRow.ID) -> Void)?
    @Environment(Account.self) private var account

    private var tracks: [Track] { rows.map(\.track) }

    var body: some View {
        List {
            header
                .listRowSeparator(.hidden)
            if rows.isEmpty {
                ContentUnavailableView(
                    "This Playlist Is Empty", systemImage: "music.note.list",
                    description: Text("Use “Add to Playlist” on any song or album to fill it.")
                )
                .listRowSeparator(.hidden)
            }
            ForEach(rows) { row in
                let remove = remove.map { remove in { remove(row.id) } }
                SongRow(track: row.track, page: .playlist(playlist.id), remove: remove) {
                    account.play(tracks, from: rows.firstIndex { $0.id == row.id })
                }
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
                SongCount(count: rows.count, duration: rows.reduce(0) { $0 + $1.track.duration })
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        } buttons: {
            if !rows.isEmpty {
                PlayButtons { account.play(tracks, shuffled: $0) }
            }
        }
        .padding(.vertical, 8)
    }
}
