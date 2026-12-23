import RainyModel
import RainyScreens
import SwiftUI

/// Recorded shows and live stations.
struct RadioView: View {
    @Bindable var model: RadioModel
    @State private var shows = Loader<[ProgramShow]>()
    @State private var stations = Loader<[RadioStation]>()

    var body: some View {
        Group {
            switch model.column {
            case .programs: ShowsView(loader: shows)
            case .stations: StationsView(loader: stations)
            }
        }
        .pinnedBar("Radio") {
            Picker("Radio", selection: $model.column) {
                Text("Programs").tag(RadioModel.Column.programs)
                Text("Stations").tag(RadioModel.Column.stations)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)
            .pageMargins(.horizontal)
            .padding(.vertical, 8)
        }
    }
}
