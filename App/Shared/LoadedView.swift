import RainyAPI
import RainyScreens
import SwiftUI

/// Shows what was loaded. Content that is there stays, whatever happens to the next request.
struct LoadedView<Value: Sendable, Content: View, Placeholder: View>: View {
    let loader: Loader<Value>
    @ViewBuilder let content: (Value) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    var body: some View {
        if let value = loader.value {
            content(value)
                .connectionBanner(loader.error) { await loader.reload() }
        } else if let error = loader.error {
            FailureView(error: error) { await loader.reload() }
        } else {
            placeholder()
        }
    }
}
