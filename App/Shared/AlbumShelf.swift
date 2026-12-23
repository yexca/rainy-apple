import RainyModel
import SwiftUI

/// Albums side by side.
struct AlbumShelf: View {
    let albums: [Album]
    var showsYear = false
    /// In a list on the Mac, the row already keeps the distance.
    var isInList = false
    @Environment(\.horizontalSizeClass) private var width
    @ScaledMetric(relativeTo: .subheadline) private var cardWidth = 150

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(albums) { album in
                    AlbumCard(album: album, showsYear: showsYear)
                        .frame(width: min(cardWidth, 260))
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, margin, for: .scrollContent)
    }

    private var margin: CGFloat {
        #if os(macOS)
        isInList ? 0 : width.pageMargin
        #else
        width.pageMargin
        #endif
    }
}
