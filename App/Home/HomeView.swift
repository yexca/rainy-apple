import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct HomeView: View {
    @Environment(Account.self) private var account
    @State private var loader = Loader<Home>()
    #if os(iOS)
    @State private var showsSettings = false
    #endif

    var body: some View {
        LoadedView(loader: loader) { home in
            if home.stats?.tracks == 0 {
                ContentUnavailableView(
                    "Your Library Is Empty", systemImage: "music.note.house",
                    description: Text("Add music in Rainy’s web app, and it shows up here.")
                )
            } else {
                HomeShelves(home: home, reshuffle: reshuffle)
            }
        } placeholder: {
            GridPlaceholder()
        }
        .navigationTitle("Home")
        .refreshable { await loader.reload() }
        .task(id: account.version) {
            await loader.update(to: account.version) { () throws(APIError) in try await account.send(.home()) }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Shuffle All", systemImage: "shuffle") {
                    Task { await account.play(.library, shuffled: true) }
                }
            }
            #if os(iOS)
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "person.crop.circle") { showsSettings = true }
            }
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $showsSettings) { SettingsSheet() }
        #endif
    }

    private func reshuffle() {
        Task {
            await loader.reload { () throws(APIError) in try await account.send(.home(reshuffle: true)) }
        }
    }
}
