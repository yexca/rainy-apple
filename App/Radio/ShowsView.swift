import RainyModel
import RainyScreens
import SwiftUI

/// The shows with how far the listener is, the most recent ones first.
struct ShowsView: View {
    let loader: Loader<[ProgramShow]>
    @Environment(Account.self) private var account

    var body: some View {
        LoadedView(loader: loader) { shows in
            if shows.isEmpty {
                BlankPage(
                    "No Programs Yet", symbol: "mic", pose: .empty,
                    description: "In Rainy’s web app, a library manager can mark folders of recorded shows as programs."
                )
            } else {
                ScrollView {
                    CoverGrid {
                        ForEach(shows) { AlbumCard(album: $0.album, note: $0.note) }
                    }
                    .pageMargins()
                    CompanionRoom()
                }
            }
        } placeholder: {
            GridPlaceholder()
        }
        .refreshable { await loader.reload() }
        .task(id: account.showsVersion) { await loader.loadShows(from: account) }
    }
}

private extension ProgramShow {
    /// `12 episodes · 2 in progress`.
    var note: Text {
        let count = Text("\(episodes) episodes")
        return switch progress {
        case .open: count
        case .inProgress(let episodes): Text("\(count) · \(Text("\(episodes) in progress"))")
        case .allPlayed: Text("\(count) · \(Text("All played"))")
        }
    }
}
