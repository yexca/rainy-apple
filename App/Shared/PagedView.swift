import RainyModel
import RainyScreens
import SwiftUI

/// Shows a list that is loaded page by page, by the rules of `LoadedView`.
struct PagedView<Item: Identifiable & Decodable & Sendable, Query: Hashable & Sendable, Content: View,
    Placeholder: View, Empty: View>: View where Item.ID: Sendable {
    let list: PagedList<Item, Query>
    @ViewBuilder let content: () -> Content
    @ViewBuilder let placeholder: () -> Placeholder
    @ViewBuilder let empty: () -> Empty

    var body: some View {
        if !list.items.isEmpty {
            content()
                .connectionBanner(list.error) { await list.reload() }
        } else if let error = list.error {
            FailureView(error: error) { await list.reload() }
        } else if list.total == nil {
            placeholder()
        } else {
            empty()
        }
    }
}
