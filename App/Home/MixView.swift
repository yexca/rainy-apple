import RainyModel
import RainyScreens
import SwiftUI

/// The songs of a mix.
struct MixView: View {
    let kind: Mix.Kind
    let model: HomeModel
    @Environment(Account.self) private var account

    private var tracks: [Track] { model.mix(kind).value?.tracks ?? [] }

    var body: some View {
        LoadedView(loader: model.mix(kind)) { mix in
            if mix.tracks.isEmpty {
                BlankPage(
                    "Nothing to Pick Yet", symbol: "sparkles", pose: .empty,
                    description: "A mix appears once the library has songs."
                )
            } else {
                MixSongs(mix: mix)
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle(Text(kind.title))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await model.mix(kind).reload() }
        .keepsCurrent(for: account.version) { await model.loadMixes(at: $0, in: $1, from: account) }
        .toolbar {
            if !tracks.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu("More", systemImage: "ellipsis") { CollectionActions(collection: .songs(tracks)) }
                        .inBar()
                }
            }
        }
    }
}
