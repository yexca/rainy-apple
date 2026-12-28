import RainyScreens
import SwiftUI

extension View {
    /// Lets the menus inside share a song. A view that covers the window needs its own.
    func sharesSongs() -> some View { modifier(SharesSongs()) }
}

private struct SharesSongs: ViewModifier {
    @State private var request = ShareRequest()

    func body(content: Content) -> some View {
        content
            .environment(request)
            .sheet(item: $request.song) { ShareSheet(song: $0) }
    }
}
