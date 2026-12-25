import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct ArtistView: View {
    let id: Artist.ID
    @Environment(Account.self) private var account
    @State private var loader = Loader<ArtistDetail>()

    var body: some View {
        LoadedView(loader: loader) { detail in
            ArtistContent(detail: detail)
        } placeholder: {
            GridPlaceholder()
        }
        .navigationTitle(loader.value?.artist.name ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .notesCover(loader.value?.artist.coverArt, of: .artist(id), error: loader.error)
        .refreshable { await loader.reload() }
        .task(id: account.version) {
            await loader.update(to: account.version) { () throws(APIError) in try await account.send(.artist(id)) }
        }
        .toolbar {
            if let artist = loader.value?.artist {
                ToolbarItem(placement: .primaryAction) { StarButton(item: artist).inBar() }
                // A merged name answers with the artist it belongs to.
                if let songs = artist.songs {
                    ToolbarItem(placement: .primaryAction) {
                        Menu("More", systemImage: "ellipsis") { CollectionActions(collection: songs) }
                            .inBar()
                    }
                }
            }
        }
    }
}
