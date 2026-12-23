import RainyModel
import RainyScreens
import SwiftUI

/// The end of what is loaded: more on its way, or a page that failed.
struct PagedFooter<Item: Identifiable & Decodable & Sendable, Query: Hashable & Sendable>: View
where Item.ID: Sendable {
    let list: PagedList<Item, Query>

    var body: some View {
        if list.hasMore {
            Group {
                if list.error != nil {
                    Button("Try Again", systemImage: "arrow.clockwise") { Task { await list.loadMore() } }
                } else {
                    ProgressView()
                        .onAppear { Task { await list.loadMore() } }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 60)
        }
    }
}
