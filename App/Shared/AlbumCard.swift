import RainyModel
import RainyScreens
import SwiftUI

/// An album in a grid or a shelf.
struct AlbumCard: View {
    let album: Album
    /// Under the name instead of the artist.
    var showsYear = false
    /// Likewise, for what only this list knows.
    var note: Text?
    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        NavigationLink(value: Destination.album(album.id)) {
            VStack(alignment: .leading, spacing: 6) {
                CoverView(
                    cover: album.coverArt, width: 180, cornerRadius: 10,
                    symbol: album.program ? "mic" : "square.stack", placeholder: album.placeholder)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(album.name)
                            .foregroundStyle(.primary)
                        if account.stars.isStarred(album) {
                            Image(systemName: "star.fill")
                                .imageScale(.small)
                                .foregroundStyle(.tint)
                                .accessibilityLabel("In Favorites")
                        }
                    }
                    (note ?? Text(verbatim: showsYear && album.year > 0 ? String(album.year) : album.artist))
                        .foregroundStyle(.quiet)
                        .lineLimit(note != nil || textSize.isAccessibilitySize ? 2 : 1)
                }
                .font(.subheadline)
                .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                .multilineTextAlignment(.leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            CollectionActions(collection: .album(album.id), download: .album(album))
            StarButton(item: album)
            Divider()
            ArtistLinks(artists: album.artists, fallback: album.artistId, page: nil)
        }
    }
}
