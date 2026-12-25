import RainyAPI
import SwiftUI

/// A whole page that could not be loaded.
struct FailureView: View {
    let error: APIError
    let retry: () async -> Void

    @State private var isRetrying = false

    var body: some View {
        BlankPage(title: error.title, symbol: symbol, pose: pose) {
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

    private var pose: MascotPose {
        switch error {
        case .server(_, .notFound, _): .lost
        case .server(_, .forbidden, _): .forbidden
        default: .offline
        }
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
