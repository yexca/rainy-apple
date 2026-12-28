import SwiftUI

/// A section with a title, of a `PageList` or of the queue.
struct PageSection<Rows: View, Title: View, Accessory: View>: View {
    @ViewBuilder let rows: Rows
    @ViewBuilder let title: Title
    /// A button at the end of the title.
    @ViewBuilder let accessory: Accessory
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var textSize
    #endif

    var body: some View {
        #if os(iOS)
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        // A header would stay at the top without a background, and take the taps of the rows below. A row scrolls away.
        Section {
            layout {
                title
                    // As the system has it in a header.
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                accessory
            }
            .listRowSeparator(.hidden)
            // With the space between sections, it stands where a header would.
            .listRowInsets(.top, 21)
            .listRowInsets(.bottom, 9)
            rows
        }
        .listSectionSpacing(10)
        #else
        Section {
            rows
        } header: {
            HStack {
                title
                Spacer()
                accessory
            }
        }
        #endif
    }
}

extension PageSection where Accessory == EmptyView {
    init(@ViewBuilder rows: () -> Rows, @ViewBuilder title: () -> Title) {
        self.init(rows: rows, title: title) {}
    }
}
