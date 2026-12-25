import RainyScreens
import SwiftUI

/// The parts of the library as a list, for a narrow window.
struct LibraryView: View {
    var body: some View {
        List(LibrarySection.allCases, id: \.self) { section in
            NavigationLink(value: Destination.section(section)) {
                Label(String(localized: section.title), systemImage: section.symbol)
            }
            .coverColoredRows()
        }
        .navigationTitle("Library")
    }
}
