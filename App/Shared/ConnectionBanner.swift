import RainyAPI
import SwiftUI

extension View {
    /// Says above content from before that the server does not answer now.
    func connectionBanner(_ error: APIError?, retry: @escaping () async -> Void) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            if let error { ConnectionBanner(error: error, retry: retry) }
        }
    }
}

private struct ConnectionBanner: View {
    let error: APIError
    let retry: () async -> Void

    private var symbol: String { error.isConnection ? "wifi.exclamationmark" : "exclamationmark.triangle" }

    var body: some View {
        HStack {
            Label(String(localized: error.title), systemImage: symbol)
            Spacer()
            Button("Try Again") { Task { await retry() } }
                .buttonStyle(.borderless)
        }
        .font(.callout)
        .pageMargins(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
