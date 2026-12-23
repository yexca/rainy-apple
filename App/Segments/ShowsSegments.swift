import SwiftUI

extension View {
    /// Lets the songs inside show what their file has. The list belongs to the window: a sheet of the page would close
    /// when the width changes. A view that covers the window needs its own.
    func showsSegments() -> some View { modifier(ShowsSegments()) }
}

private struct ShowsSegments: ViewModifier {
    @State private var request = SegmentsRequest()

    func body(content: Content) -> some View {
        content
            .environment(request)
            .sheet(item: $request.track) { SegmentsView(track: $0) }
    }
}
