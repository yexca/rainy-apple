import RainyScreens
import SwiftUI

/// A list with nothing in it because of its filters.
struct NothingMatches: View {
    let title: LocalizedStringResource
    let symbol: String
    let filter: ListFilterModel

    var body: some View {
        BlankPage(title: title, symbol: symbol, pose: .lost) {
            if filter.genre == nil, filter.years == nil, !filter.isStarred {
                Text("Try a different name.")
            } else {
                Text("Try removing a filter.")
            }
        } actions: {
            Button("Clear Filters") { filter.clear() }
        }
    }
}
