import RainyModel
import SwiftUI

struct HomeShelves: View {
    let home: Home
    let reshuffle: () -> Void

    #if os(macOS)
    private static let buttonSize = 28.0
    #else
    private static let buttonSize = 44.0
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !home.random.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Discover") {
                            Button("Show Other Albums", systemImage: "arrow.clockwise", action: reshuffle)
                                .buttonStyle(.icon(size: Self.buttonSize, isQuiet: true))
                                // The symbol ends where the page does, and the title stays as high as the others.
                                .padding(.vertical, (22 - Self.buttonSize) / 2)
                                .padding(.trailing, (16 - Self.buttonSize) / 2)
                        }
                        .pageMargins(.horizontal)
                        AlbumShelf(albums: home.random)
                    }
                }
                if !home.recentlyPlayed.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle("Recently Played").pageMargins(.horizontal)
                        AlbumShelf(albums: home.recentlyPlayed)
                    }
                }
                if !home.recentlyAdded.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle("Recently Added").pageMargins(.horizontal)
                        AlbumShelf(albums: home.recentlyAdded)
                    }
                }
            }
            .padding(.vertical)
        }
    }
}
