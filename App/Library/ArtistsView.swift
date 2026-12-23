import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct ArtistsView: View {
    @Environment(Account.self) private var account
    @State private var loader = Loader<[ArtistSection]>()

    var body: some View {
        LoadedView(loader: loader) { sections in
            if sections.isEmpty {
                ContentUnavailableView("No Artists Yet", systemImage: "music.microphone")
            } else {
                List(sections) { section in
                    Section(section.letter) {
                        ForEach(section.artists) { artist in
                            NavigationLink(value: Destination.artist(artist.id)) { ArtistLabel(artist: artist) }
                                .contextMenu {
                                    CollectionActions(collection: .artist(artist.id))
                                    StarButton(item: artist)
                                }
                        }
                    }
                    .sectionIndexLabel(Text(section.letter))
                }
                .pageList()
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle("Artists")
        .refreshable { await loader.reload() }
        .task(id: account.version) {
            await loader.update(to: account.version) { () throws(APIError) in try await account.artists() }
        }
    }
}
