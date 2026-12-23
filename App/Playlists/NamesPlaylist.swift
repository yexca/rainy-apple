import RainyScreens
import SwiftUI

extension View {
    /// Asks for the name of a new playlist.
    func namesPlaylist(_ playlist: NewPlaylist, create: @escaping () -> Void) -> some View {
        modifier(NamesPlaylist(playlist: playlist, create: create))
    }
}

private struct NamesPlaylist: ViewModifier {
    @Bindable var playlist: NewPlaylist
    let create: () -> Void

    func body(content: Content) -> some View {
        // Read here: a change that only the alert's content reads does not always update the alert.
        let isBlank = !playlist.hasName
        content.alert("New Playlist", isPresented: $playlist.isAsking) {
            TextField("Name", text: $playlist.name)
            Button("Create", action: create)
                .disabled(isBlank)
            Button("Cancel", role: .cancel) { playlist.name = "" }
        }
    }
}
