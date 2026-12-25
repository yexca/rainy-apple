import RainyModel
import RainyScreens
import SwiftUI

/// The page of an album, or of a show.
struct AlbumView: View {
    @Environment(Account.self) private var account
    @State private var model: AlbumModel

    init(id: Album.ID) { _model = State(initialValue: AlbumModel(id)) }

    private var album: Album? { model.loader.value?.detail.album }

    var body: some View {
        LoadedView(loader: model.loader) { content in
            if let show = content.show {
                ShowEpisodes(model: model, album: content.detail.album, show: show)
            } else {
                AlbumSongs(detail: content.detail)
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle(album?.name ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .notesCover(album?.coverArt, of: .album(model.id), error: model.loader.error)
        .refreshable { await model.reload(from: account) }
        .task(id: account.version) { await model.load(from: account) }
        .toolbar {
            if let album {
                if account.downloadControl(for: .album(album)) != nil {
                    ToolbarItem(placement: .primaryAction) { DownloadButton(item: .album(album)) }
                }
                ToolbarItem(placement: .primaryAction) { StarButton(item: album).inBar() }
                ToolbarItem(placement: .primaryAction) {
                    Menu("More", systemImage: "ellipsis") {
                        CollectionActions(collection: .album(album.id), download: .album(album))
                        Divider()
                        ArtistLinks(artists: album.artists, fallback: album.artistId, page: .album(album.id))
                    }
                    .inBar()
                }
            }
        }
    }
}
