import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct FavoritesView: View {
    enum Kind: Hashable { case songs, albums, artists }

    @Environment(Account.self) private var account
    @State private var loader = Loader<SearchResult>()
    @State private var kind = Kind.songs

    private struct Version: Hashable {
        var account: Account.Version
        var stars: Int
    }

    private var version: Version { Version(account: account.version, stars: account.stars.version) }

    var body: some View {
        LoadedView(loader: loader) { found in
            switch kind {
            case .songs: FavoriteSongs(tracks: found.tracks.filter(account.stars.isStarred))
            case .albums: FavoriteAlbums(albums: found.albums.filter(account.stars.isStarred))
            case .artists: FavoriteArtists(artists: found.artists.filter(account.stars.isStarred))
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .safeAreaBar(edge: .top) {
            Picker("Favorites", selection: $kind) {
                Text("Songs").tag(Kind.songs)
                Text("Albums").tag(Kind.albums)
                Text("Artists").tag(Kind.artists)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)
            .pageMargins(.horizontal)
            .padding(.vertical, 8)
        }
        .navigationTitle("Favorites")
        .refreshable { await loader.reload() }
        .task(id: version) {
            await loader.update(to: version) { () throws(APIError) in try await account.send(.starred) }
        }
    }
}
