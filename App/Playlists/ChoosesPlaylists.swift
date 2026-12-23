import RainyScreens
import SwiftUI

extension View {
    /// Lets the menus inside ask for a playlist. A view that covers the window needs its own.
    func choosesPlaylists() -> some View { modifier(ChoosesPlaylists()) }
}

private struct ChoosesPlaylists: ViewModifier {
    @State private var request = PlaylistRequest()

    func body(content: Content) -> some View {
        content
            .environment(request)
            .sheet(item: $request.songs) { PlaylistChooser(songs: $0) }
    }
}
