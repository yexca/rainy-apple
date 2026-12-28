import RainyScreens
import SwiftUI

/// Narrows down a list to a decade, or to one of its years.
struct YearMenu: View {
    @Bindable var filter: ListFilterModel
    let decades: [Decade]

    var body: some View {
        Menu {
            item(Text("All Years"), chooses: nil)
            Divider()
            ForEach(decades) { decade in
                Menu(decade.range.title) {
                    item(Text("Whole Decade"), chooses: decade.range)
                    Divider()
                    ForEach(decade.years, id: \.self) { item(Text(($0...$0).title), chooses: $0...$0) }
                }
            }
        } label: {
            Label("Year", systemImage: "calendar")
            if let years = filter.years { Text(years.title) }
        }
    }

    /// A picker would need all of its choices in one menu.
    private func item(_ title: Text, chooses years: ClosedRange<Int>?) -> some View {
        Toggle(isOn: Binding { filter.years == years } set: { if $0 { filter.years = years } }) { title }
    }
}
