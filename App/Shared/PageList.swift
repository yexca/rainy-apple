import RainyScreens
import SwiftUI

/// A list that is a page of its own.
struct PageList<Rows: View>: View {
    @ViewBuilder let rows: Rows
    @Environment(\.coverPalette) private var palette

    var body: some View {
        // Each row has a background of its own, which would hide the colors of the page.
        List { rows.listRowBackground(palette == nil ? nil : Color.clear) }
            .pageList()
    }
}
