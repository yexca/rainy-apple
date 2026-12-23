import SwiftUI

/// As many columns of covers as fit, fewer with larger text.
struct CoverGrid<Content: View>: View {
    @ViewBuilder let content: Content
    @ScaledMetric(relativeTo: .subheadline) private var minimum = 150

    private var column: GridItem { GridItem(.adaptive(minimum: min(minimum, 300)), spacing: 16, alignment: .top) }

    var body: some View {
        LazyVGrid(columns: [column], spacing: 20) {
            content
        }
    }
}
