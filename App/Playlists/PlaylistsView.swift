import RainyModel
import RainyScreens
import SwiftUI

struct PlaylistsView: View {
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator

    var body: some View {
        LoadedView(loader: account.playlists) { playlists in
            if playlists.isEmpty {
                BlankPage(
                    "No Playlists Yet", symbol: "music.note.list", pose: .empty,
                    description: "Create a playlist to collect songs for any mood or moment."
                )
            } else {
                PageList {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: Destination.playlist(playlist.id)) { PlaylistLabel(playlist: playlist) }
                            .contextMenu {
                                CollectionActions(collection: .playlist(playlist.id), download: .playlist(playlist))
                            }
                    }
                    CompanionRoom()
                }
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle("Playlists")
        .refreshable { await account.playlists.reload() }
        .toolbar {
            if !account.isReadOnly {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Playlist", systemImage: "plus") { navigator.newPlaylist.isAsking = true }
                        .disabled(navigator.newPlaylist.isCreating)
                        .inBar()
                }
            }
        }
    }
}
