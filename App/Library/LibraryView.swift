import RainyScreens
import SwiftUI

/// The parts of the library as a list, for a narrow window.
struct LibraryView: View {
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator

    var body: some View {
        List(navigator.sections(for: account), id: \.self) { section in
            NavigationLink(value: Destination.section(section)) {
                Label(String(localized: section.title), systemImage: section.symbol)
            }
            .coverColoredRows()
        }
        .navigationTitle("Library")
    }
}
