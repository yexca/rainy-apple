import RainyScreens
import SwiftUI

/// Narrows down a list by more than its text.
struct FilterMenu: View {
    @Bindable var filter: ListFilterModel
    let offersGenres: Bool
    let chooseGenre: () -> Void
    @Environment(Account.self) private var account

    private var isActive: Bool { !filter.filter.isEmpty }
    private var symbol: String { "line.3.horizontal.decrease" + (isActive ? ".circle.fill" : "") }

    var body: some View {
        Menu("Filter", systemImage: symbol) {
            if !account.isReadOnly {
                Toggle("Favorites", systemImage: "star", isOn: $filter.isStarred)
            }
            if offersGenres {
                Button(action: chooseGenre) {
                    Label("Genre…", systemImage: "guitars")
                    if let genre = filter.genre { Text(genre) }
                }
            }
            if let decades = filter.decades.value, !decades.isEmpty { YearMenu(filter: filter, decades: decades) }
            if isActive {
                Divider()
                Button("Clear Filters", systemImage: "xmark") { filter.clear() }
            }
        }
        .inBar()
    }
}
