import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct AlbumsView: View {
    @Environment(Account.self) private var account
    @AppStorage("albumSort") private var sort = AlbumSort.recent
    @AppStorage("albumOrder") private var order = RainyAPI.SortOrder.descending
    @State private var list = PagedList<Album, AlbumQuery>()
    /// Another number is another random order.
    @State private var seed = UInt32.random(in: 1 ... .max)

    private var query: AlbumQuery { sort.query(order, seed: seed) }

    private struct Version: Hashable {
        var account: Account.Version
        var query: AlbumQuery
    }

    var body: some View {
        PagedView(list: list) {
            ScrollView {
                CoverGrid {
                    ForEach(list.items) { album in
                        AlbumCard(album: album)
                            // Not a task of the view: the page should arrive although this card scrolled away.
                            .onAppear { Task { await list.appeared(album) } }
                    }
                }
                .pageMargins()
                PagedFooter(list: list)
            }
        } placeholder: {
            GridPlaceholder()
        } empty: {
            ContentUnavailableView("No Albums Yet", systemImage: "square.stack")
        }
        .navigationTitle("Albums")
        .refreshable { await refresh() }
        .task(id: Version(account: account.version, query: query)) {
            await list.update(to: account.version, query: query) { query, offset, limit throws(APIError) in
                try await account.send(.albums(query, offset: offset, limit: limit))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SortMenu(sort: $sort, order: $order, isDirected: sort != .random, title: \.title)
            }
        }
    }

    private func refresh() async {
        if sort == .random { seed = .random(in: 1 ... .max) } else { await list.reload() }
    }
}
