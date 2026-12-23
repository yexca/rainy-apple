import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct AlbumView: View {
    let id: Album.ID
    @Environment(Account.self) private var account
    @State private var loader = Loader<AlbumDetail>()

    var body: some View {
        LoadedView(loader: loader) { detail in
            AlbumSongs(detail: detail)
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle(loader.value?.album.name ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await loader.reload() }
        .task(id: account.version) {
            await loader.update(to: account.version) { () throws(APIError) in try await account.send(.album(id)) }
        }
        .toolbar {
            if let album = loader.value?.album {
                ToolbarItem(placement: .primaryAction) { StarButton(item: album) }
                ToolbarItem(placement: .primaryAction) {
                    Menu("More", systemImage: "ellipsis") {
                        CollectionActions(collection: .album(id))
                        Divider()
                        ArtistLinks(artists: album.artists, fallback: album.artistId, page: .album(id))
                    }
                }
            }
        }
    }
}
