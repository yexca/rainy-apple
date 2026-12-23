import RainyAPI
import SwiftUI

/// A whole page that could not be loaded.
struct FailureView: View {
    let error: APIError
    let retry: () async -> Void

    @State private var isRetrying = false

    var body: some View {
        ContentUnavailableView {
            Label(String(localized: error.title), systemImage: symbol)
        } description: {
            Text(error.message)
        } actions: {
            if !isGone {
                Button("Try Again", action: tryAgain)
                    .disabled(isRetrying)
            }
        }
    }

    private var isGone: Bool {
        if case .server(_, .notFound, _) = error { true } else { false }
    }

    private var symbol: String {
        if isGone { return "questionmark.folder" }
        return error.isConnection ? "wifi.exclamationmark" : "exclamationmark.triangle"
    }

    private func tryAgain() {
        isRetrying = true
        Task {
            await retry()
            isRetrying = false
        }
    }
}
