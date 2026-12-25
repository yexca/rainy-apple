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
                BlankPage(
                    "No Radio Stations Yet", symbol: "dot.radiowaves.left.and.right", pose: .empty,
                    description: "An administrator can add Internet radio stations in Rainy’s web app."
                )
            } else {
                PageList {
                    Section {
                        ForEach(stations) { StationRow(station: $0) }
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                    CompanionRoom()
                }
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
