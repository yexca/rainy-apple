import RainyModel
import SwiftUI

/// A titled grid of an artist's albums; nothing when there are none.
struct AlbumSection: View {
    let title: LocalizedStringResource
    let albums: [Album]

    var body: some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title)
                CoverGrid {
                    ForEach(albums) { AlbumCard(album: $0, showsYear: true) }
                }
            }
        }
    }
}
