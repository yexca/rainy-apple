import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct FavoritesView: View {
    @Bindable var model: FavoritesModel
    @Environment(Account.self) private var account
    @State private var loader = Loader<SearchResult>()

    private struct Version: Hashable {
        var account: Account.Version
        var stars: Int
    }

    private var version: Version { Version(account: account.version, stars: account.stars.version) }

    var body: some View {
        LoadedView(loader: loader) { found in
            switch model.column {
            case .songs: FavoriteSongs(tracks: found.tracks.filter(account.stars.isStarred))
            case .albums: FavoriteAlbums(albums: found.albums.filter(account.stars.isStarred))
            case .artists: FavoriteArtists(artists: found.artists.filter(account.stars.isStarred))
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .pinnedBar("Favorites") {
            Picker("Favorites", selection: $model.column) {
                Text("Songs").tag(FavoritesModel.Column.songs)
                Text("Albums").tag(FavoritesModel.Column.albums)
                Text("Artists").tag(FavoritesModel.Column.artists)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)
            .pageMargins(.horizontal)
            .padding(.vertical, 8)
        }
        .refreshable { await loader.reload() }
        .task(id: version) {
            await loader.update(to: version) { () throws(APIError) in try await account.send(.starred) }
        }
    }
}
