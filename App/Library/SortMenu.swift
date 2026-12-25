import RainyAPI
import RainyScreens
import SwiftUI

/// Chooses how a list is sorted. Another order starts the way round that makes sense for it.
struct SortMenu<Sort: ListSort>: View {
    @Binding var sort: Sort
    @Binding var order: RainyAPI.SortOrder
    /// Random order has no direction.
    let isDirected: Bool
    let title: (Sort) -> LocalizedStringResource

    var body: some View {
        Menu("Sort By", systemImage: "arrow.up.arrow.down") {
            Picker("Sort By", selection: $sort) {
                ForEach(Array(Sort.allCases), id: \.self) { sort in
                    Text(title(sort)).tag(sort)
                }
            }
            if isDirected {
                Picker("Order", selection: $order) {
                    Text("Ascending").tag(RainyAPI.SortOrder.ascending)
                    Text("Descending").tag(RainyAPI.SortOrder.descending)
                }
            }
        }
        .pickerStyle(.inline)
        .inBar()
        .onChange(of: sort) { order = sort.firstOrder }
    }
}
