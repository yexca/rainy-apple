import RainyModel
import RainyScreens
import SwiftUI

struct HomeShelves: View {
    let model: HomeModel
    let home: Home
    @Environment(Account.self) private var account

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ForYouShelf(model: model)
                PicksShelf(model: model)
                if !home.random.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Discover") {
                            RefreshButton(title: "Show Other Albums") { await model.reshuffle(from: account) }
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
            CompanionRoom()
        }
    }
}
