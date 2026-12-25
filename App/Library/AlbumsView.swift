import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct AlbumsView: View {
    @Environment(Account.self) private var account
    @AppStorage("albumSort") private var sort = AlbumSort.recent
    @AppStorage("albumOrder") private var order = RainyAPI.SortOrder.descending
    @State private var filter: ListFilterModel
    @State private var list = PagedList<Album, AlbumQuery>()
    /// Another number is another random order.
    @State private var seed = UInt32.random(in: 1 ... .max)

    init(filter: ListFilterModel) { _filter = State(initialValue: filter) }

    private var query: AlbumQuery { sort.query(order, seed: seed, filter: filter.filter) }

    private struct Version: Hashable {
        var account: Account.ListVersion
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
                CompanionRoom()
            }
            // Another list starts at its top.
            .id(list.query)
        } placeholder: {
            GridPlaceholder()
        } empty: {
            if list.query?.filter.isEmpty == false {
                NothingMatches(title: "No Matching Albums", symbol: "square.stack", filter: filter)
            } else {
                BlankPage("No Albums Yet", symbol: "square.stack", pose: .empty)
            }
        }
        .navigationTitle("Albums")
        .refreshable { await refresh() }
        .task(id: Version(account: account.version(for: query), query: query)) {
            await list.update(to: account.version(for: query), query: query) { query, offset, limit throws(APIError) in
                try await account.send(.albums(query, offset: offset, limit: limit))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SortMenu(sort: $sort, order: $order, isDirected: sort != .random, title: \.title)
            }
        }
        .filtered(by: filter, genresOf: .albums, prompt: "Filter Albums")
    }

    private func refresh() async {
        if sort == .random { seed = .random(in: 1 ... .max) } else { await list.reload() }
    }
}
