import RainyScreens
import SwiftUI

extension View {
    /// A field that narrows down the list of this page. The prompt says so, because the search of the library looks
    /// alike.
    func filteredByText(_ filter: ListFilterModel, prompt: LocalizedStringResource) -> some View {
        modifier(FiltersByText(filter: filter, prompt: prompt))
    }

    /// The field, and what else narrows down a list of albums or songs.
    func filtered(by filter: ListFilterModel, genresOf use: GenreUse, prompt: LocalizedStringResource) -> some View {
        modifier(FiltersList(filter: filter, use: use))
            .filteredByText(filter, prompt: prompt)
    }
}

private struct FiltersByText: ViewModifier {
    @Bindable var filter: ListFilterModel
    let prompt: LocalizedStringResource
    #if os(iOS)
    // The system would hide the field in a narrow window, and in others show it as the symbol of the search.
    private let placement = SearchFieldPlacement.navigationBarDrawer(displayMode: .always)
    #else
    private let placement = SearchFieldPlacement.automatic
    #endif

    func body(content: Content) -> some View {
        content
            .searchable(text: $filter.text, placement: placement, prompt: Text(prompt))
            .autocorrectionDisabled()
            .task(id: filter.text) { await filter.applyText() }
    }
}

private struct FiltersList: ViewModifier {
    let filter: ListFilterModel
    let use: GenreUse
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator

    /// A library without genres has nothing to choose. When they could not be loaded, the chooser tries again.
    private var offersGenres: Bool {
        guard let genres = filter.genres.value else { return filter.genres.error != nil }
        return filter.genre != nil || !genres.names(for: use).isEmpty
    }

    private var offersYears: Bool { filter.years != nil || filter.decades.value?.isEmpty == false }

    func body(content: Content) -> some View {
        content
            // What says that nothing matches is smaller than the page, and the filters stay at the top.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Not a bar: its effect at the edge would blur a large title.
            .safeAreaInset(edge: .top, spacing: 0) { ActiveFilters(filter: filter) }
            .toolbar {
                // A demo server has no favorites.
                if offersGenres || offersYears || !account.isReadOnly {
                    ToolbarItem(placement: .primaryAction) {
                        FilterMenu(filter: filter, offersGenres: offersGenres) {
                            navigator.genreChoice = GenreChoice(for: filter, of: use)
                        }
                    }
                }
            }
            .task(id: account.version) { await filter.loadGenres(from: account) }
            .task(id: account.version) { await filter.loadDecades(for: use, from: account) }
    }
}
