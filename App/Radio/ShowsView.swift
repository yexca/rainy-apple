import RainyAPI
import RainyKit
import RainyModel
import RainyScreens
import SwiftUI

/// The shows with how far the listener is, the most recent ones first.
struct ShowsView: View {
    let loader: Loader<[ProgramShow]>
    @Environment(Account.self) private var account

    private struct Version: Hashable {
        var account: Account.Version
        var progress: ListeningProgress
    }

    private var version: Version { Version(account: account.version, progress: account.session.progress) }

    var body: some View {
        LoadedView(loader: loader) { shows in
            if shows.isEmpty {
                ContentUnavailableView(
                    "No Programs Yet", systemImage: "mic",
                    description: Text("""
                        In Rainy’s web app, a library manager can mark folders of recorded shows as programs.
                        """)
                )
            } else {
                ScrollView {
                    CoverGrid {
                        ForEach(shows) { AlbumCard(album: $0.album, note: $0.note) }
                    }
                    .pageMargins()
                }
            }
        } placeholder: {
            GridPlaceholder()
        }
        .refreshable { await loader.reload() }
        .task(id: version) {
            await loader.update(to: version) { () throws(APIError) in try await account.send(.programs) }
        }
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
