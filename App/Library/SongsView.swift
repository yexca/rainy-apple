import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct SongsView: View {
    @Environment(Account.self) private var account
    @AppStorage("songSort") private var sort = SongSort.title
    @AppStorage("songOrder") private var order = RainyAPI.SortOrder.ascending
    @State private var filter: ListFilterModel
    @State private var list = PagedList<Track, TrackQuery>()

    init(filter: ListFilterModel) { _filter = State(initialValue: filter) }

    private var query: TrackQuery { sort.query(order, filter: filter.filter) }

    private struct Version: Hashable {
        var account: Account.ListVersion
        var query: TrackQuery
    }

    var body: some View {
        PagedView(list: list) {
            PageList {
                ForEach(list.items) { track in
                    SongRow(track: track, page: .section(.songs)) { play(track) }
                        .onAppear { Task { await list.appeared(track) } }
                }
                PagedFooter(list: list)
                    .listRowSeparator(.hidden)
                CompanionRoom()
            }
            // Another list starts at its top.
            .id(list.query)
        } placeholder: {
            RowsPlaceholder()
        } empty: {
            if list.query?.filter.isEmpty == false {
                NothingMatches(title: "No Matching Songs", symbol: "music.note", filter: filter)
            } else {
                BlankPage("No Songs Yet", symbol: "music.note", pose: .empty)
            }
        }
        .navigationTitle("Songs")
        .refreshable { await list.reload() }
        .task(id: Version(account: account.version(for: query), query: query)) {
            await list.update(to: account.version(for: query), query: query) { query, offset, limit throws(APIError) in
                try await account.send(.tracks(query, offset: offset, limit: limit))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SortMenu(sort: $sort, order: $order, isDirected: true, title: \.title)
            }
        }
        .filtered(by: filter, genresOf: .songs, prompt: "Filter Songs")
    }

    private func play(_ track: Track) {
        guard let index = list.items.firstIndex(where: { $0.id == track.id }) else { return }
        Task { await account.play(list, from: index) }
    }
}
