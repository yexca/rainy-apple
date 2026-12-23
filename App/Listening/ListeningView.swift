import RainyScreens
import SwiftUI

/// What the listener played in a period: a report, and every single play.
struct ListeningView: View {
    /// Comes from the navigator: these views are new each time the width of the window changes.
    let model: ListeningModel
    @Environment(Account.self) private var account

    var body: some View {
        Group {
            if let error = model.failure {
                FailureView(error: error) { await model.reload() }
            } else {
                switch model.column {
                case .overview: ListeningReportView(model: model)
                case .history: HistoryView(model: model)
                }
            }
        }
        .safeAreaBar(edge: .top) { ListeningBar(model: model) }
        .navigationTitle("Listening")
        #if os(iOS)
        // The bar with the columns would blur a large title above it.
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await model.reload() }
        .keepsCurrent(for: model.version(for: account)) { await model.load(at: $0, in: $1, from: account) }
    }
}
