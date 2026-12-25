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
        PageList {
            header
                .listRowSeparator(.hidden)
            if rows.isEmpty {
                BlankPage(
                    "This Playlist Is Empty", symbol: "music.note.list", pose: .empty,
                    description: "Use “Add to Playlist” on any song or album to fill it."
                )
                .environment(\.roomForMascot, .belowHeader)
                .listRowSeparator(.hidden)
            }
            ForEach(rows) { row in
                let remove = remove.map { remove in { remove(row.id) } }
                SongRow(track: row.track, page: .playlist(playlist.id), remove: remove) {
                    account.play(tracks, from: rows.firstIndex { $0.id == row.id })
                }
            }
            CompanionRoom()
        }
        .glowsAtTheTop(of: playlist.coverArt)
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
            .foregroundStyle(.quiet)
        } buttons: {
            if !rows.isEmpty {
                PlayButtons { account.play(tracks, shuffled: $0) }
                    .disabled(!account.canPlay(tracks))
            }
        }
        .padding(.vertical, 8)
        .environment(\.placeholderArt, .playlist)
    }
}
