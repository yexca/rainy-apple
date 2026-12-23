import RainyAPI
import RainyModel
import RainyScreens
import SwiftUI

struct StationsView: View {
    let loader: Loader<[RadioStation]>
    @Environment(Account.self) private var account

    var body: some View {
        LoadedView(loader: loader) { stations in
            if stations.isEmpty {
                ContentUnavailableView(
                    "No Radio Stations Yet", systemImage: "dot.radiowaves.left.and.right",
                    description: Text("An administrator can add Internet radio stations in Rainy’s web app.")
                )
            } else {
                List {
                    Section {
                        ForEach(stations) { StationRow(station: $0) }
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                }
                .pageList()
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .refreshable { await loader.reload() }
        .task(id: account.version) {
            await loader.update(to: account.version) { () throws(APIError) in try await account.stations() }
        }
    }
}
