import RainyModel
import RainyScreens
import SwiftUI

struct PlaylistsView: View {
    @Environment(Account.self) private var account
    @State private var isCreating = false

    var body: some View {
        LoadedView(loader: account.playlists) { playlists in
            if playlists.isEmpty {
                ContentUnavailableView(
                    "No Playlists Yet", systemImage: "music.note.list",
                    description: Text("Create a playlist to collect songs for any mood or moment.")
                )
            } else {
                List(playlists) { playlist in
                    NavigationLink(value: Destination.playlist(playlist.id)) { PlaylistLabel(playlist: playlist) }
                        .contextMenu { CollectionActions(collection: .playlist(playlist.id)) }
                }
                .pageList()
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle("Playlists")
        .refreshable { await account.playlists.reload() }
        .toolbar {
            if !account.isReadOnly {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Playlist", systemImage: "plus") { isCreating = true }
                }
            }
        }
        .createsPlaylist(isPresented: $isCreating)
    }
}
