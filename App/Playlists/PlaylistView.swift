import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct PlaylistView: View {
    let id: Playlist.ID
    @Environment(Account.self) private var account
    @State private var loader = Loader<PlaylistDetail>()

    var body: some View {
        LoadedView(loader: loader) { detail in
            PlaylistSongs(detail: detail)
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle(loader.value?.playlist.name ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await loader.reload() }
        .task(id: account.playlistsVersion) {
            await loader.update(to: account.playlistsVersion) { () throws(APIError) in
                try await account.send(.playlist(id))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") { CollectionActions(collection: .playlist(id)) }
            }
        }
    }
}
