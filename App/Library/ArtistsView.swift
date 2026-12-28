import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct ArtistsView: View {
    @Environment(Account.self) private var account
    @AppStorage("artistSort") private var sort = ArtistSort.name
    @AppStorage("artistOrder") private var order = RainyAPI.SortOrder.ascending
    @State private var filter: ListFilterModel
    @State private var model = ArtistsModel()

    init(filter: ListFilterModel) { _filter = State(initialValue: filter) }

    private var query: ArtistQuery { sort.query(order, filter: filter.filter) }

    private struct Version: Hashable {
        var account: Account.ListVersion
        var query: ArtistQuery
    }

    var body: some View {
        Group {
            switch model.content {
            case .letters(let sections)?:
                letters(sections)
                    .connectionBanner(model.note) { await model.reload() }
            case .list?:
                list
                    .connectionBanner(model.note) { await model.reload() }
            case nil:
                if let error = model.error {
                    FailureView(error: error) { await model.reload() }
                } else {
                    RowsPlaceholder()
                }
            }
        }
        .navigationTitle("Artists")
        .refreshable { await model.reload() }
        .task(id: Version(account: account.version(for: query), query: query)) {
            await model.load(query, from: account)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SortMenu(sort: $sort, order: $order, isDirected: true, title: \.title)
            }
        }
        .filteredByText(filter, prompt: "Filter Artists")
    }

    @ViewBuilder private func letters(_ sections: [ArtistSection]) -> some View {
        if sections.isEmpty {
            nothing
        } else {
            PageList {
                ForEach(sections) { section in
                    PageSection {
                        ForEach(section.artists) { ArtistRow(artist: $0) }
                    } title: {
                        Text(section.letter).foregroundStyle(.sectionTitle)
                    }
                    .sectionIndexLabel(Text(section.letter))
                }
                CompanionRoom()
            }
        }
    }

    @ViewBuilder private var list: some View {
        if !model.list.items.isEmpty {
            PageList {
                ForEach(model.list.items) { artist in
                    ArtistRow(artist: artist)
                        .onAppear { Task { await model.list.appeared(artist) } }
                }
                PagedFooter(list: model.list)
                    .listRowSeparator(.hidden)
                CompanionRoom()
            }
            // Another list starts at its top.
            .id(model.list.query)
        } else if model.list.query?.filter.isEmpty == false {
            NothingMatches(title: "No Matching Artists", symbol: "music.microphone", filter: filter)
        } else {
            nothing
        }
    }

    private var nothing: some View { BlankPage("No Artists Yet", symbol: "music.microphone", pose: .empty) }
}
