import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct SearchView: View {
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator
    @State private var search = SearchModel()
    @FocusState private var isTyping: Bool

    private var playlists: [Playlist] { account.playlists.value ?? [] }

    private struct Request: Hashable {
        var term: String
        var version: Account.Version
    }

    var body: some View {
        Group {
            if search.term.isEmpty {
                RecentSearchesView { search.text = $0 }
            } else if let result = search.result {
                if search.hasFound(in: playlists) {
                    SearchResults(result: result, playlists: search.playlists(in: playlists), keep: keep)
                        .connectionBanner(search.error.map(ContentNote.failed), retry: ask)
                } else {
                    // In the words of the system's own view, which only has a symbol.
                    BlankPage(
                        "No Results for “\(search.term)”", symbol: "magnifyingglass", pose: .lost,
                        description: "Check the spelling or try a new search."
                    )
                }
            } else if let error = search.error {
                FailureView(error: error, retry: ask)
            } else {
                RowsPlaceholder()
            }
        }
        .navigationTitle("Search")
        .searchable(text: $search.text, prompt: "Music and Playlists")
        .searchFocused($isTyping)
        .autocorrectionDisabled()
        .onSubmit(of: .search) { account.searches.add(search.term) }
        .task(id: Request(term: search.term, version: account.version)) { await ask() }
        .onChange(of: navigator.wantsToType, initial: true) { startTyping() }
    }

    private func startTyping() {
        guard navigator.wantsToType else { return }
        navigator.wantsToType = false
        // The field comes with the page.
        Task { isTyping = true }
    }

    /// Not a search that found nothing, which is there when the results before it go away.
    private func keep() {
        if search.hasFound(in: playlists) { account.searches.add(search.term) }
    }

    private func ask() async {
        await search.search { term throws(APIError) in
            try await account.send(.search(term, artists: 12, albums: 18, tracks: 50))
        }
    }
}
