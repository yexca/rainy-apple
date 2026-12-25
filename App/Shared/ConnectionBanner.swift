import RainyAPI
import RainyScreens
import SwiftUI

extension View {
    /// Says above content from before that the server does not answer now.
    func connectionBanner(_ note: ContentNote?, retry: @escaping () async -> Void) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            switch note {
            case .failed(let error)?:
                let symbol = error.isConnection ? "wifi.exclamationmark" : "exclamationmark.triangle"
                ConnectionBanner(text: error.title, symbol: symbol, retry: retry)
            case .fromLastTime?:
                ConnectionBanner(text: "Offline. Showing what was here last time.", symbol: "wifi.slash", retry: retry)
            case nil:
                EmptyView()
            }
        }
    }
}

/// Floats above the page. A bar would blur a large title.
private struct ConnectionBanner: View {
    let text: LocalizedStringResource
    let symbol: String
    let retry: () async -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label(String(localized: text), systemImage: symbol)
            Button("Try Again") { Task { await retry() } }
                .buttonStyle(.borderless)
                .fontWeight(.medium)
        }
        .font(.footnote)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .onGlass()
        .glassEffect(in: .rect(cornerRadius: 18))
        .pageMargins(.horizontal)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
    }
}
