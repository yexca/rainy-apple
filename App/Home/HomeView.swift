import RainyModel
import RainyScreens
import SwiftUI

struct HomeView: View {
    /// Comes from the navigator: these views are new each time the width of the window changes.
    let model: HomeModel
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator
    #if os(iOS)
    @State private var showsSettings = false
    #endif

    private struct Visit: Hashable {
        var number: Int
        var account: Account.Version
    }

    private var visit: Visit { Visit(number: navigator.homeVisits, account: account.version) }

    var body: some View {
        LoadedView(loader: model.shelves) { home in
            if home.stats?.tracks == 0 {
                BlankPage(
                    "Your Library Is Empty", symbol: "music.note.house", pose: .empty,
                    description: "Add music in Rainy’s web app, and it shows up here."
                )
            } else {
                HomeShelves(model: model, home: home)
            }
        } placeholder: {
            GridPlaceholder()
        }
        .navigationTitle("Home")
        .refreshable { await model.reload(at: .now, from: account) }
        .task(id: account.version) { await model.loadShelves(from: account) }
        .task(id: visit) { await model.loadPicks(for: visit.number, at: .now, from: account) }
        .keepsCurrent(for: account.version) { await model.loadMixes(at: $0, in: $1, from: account) }
        .keepsCurrent(for: account.version) { await model.loadRecap(at: $0, in: $1, from: account) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Shuffle All", systemImage: "shuffle") {
                    Task { await account.play(.library, shuffled: true) }
                }
                .inBar()
            }
            #if os(iOS)
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "person.crop.circle") { showsSettings = true }
                    .inBar()
            }
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $showsSettings) { SettingsSheet() }
        #endif
    }
}
