import RainyScreens
import SwiftUI

extension View {
    /// Asks for the name of a new playlist.
    /// - Parameter songs: What the playlist starts with.
    func createsPlaylist(
        isPresented: Binding<Bool>, with songs: SongsToAdd? = nil, whenDone: @escaping () -> Void = {}
    ) -> some View {
        modifier(CreatesPlaylist(isPresented: isPresented, songs: songs, whenDone: whenDone))
    }
}

private struct CreatesPlaylist: ViewModifier {
    @Binding var isPresented: Bool
    let songs: SongsToAdd?
    let whenDone: () -> Void

    @Environment(Account.self) private var account
    @State private var name = ""

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    func body(content: Content) -> some View {
        // Read here: a change that only the alert's content reads does not always update the alert.
        let isBlank = trimmedName.isEmpty
        content.alert("New Playlist", isPresented: $isPresented) {
            TextField("Name", text: $name)
            Button("Create", action: create)
                .disabled(isBlank)
            Button("Cancel", role: .cancel) { name = "" }
        }
    }

    private func create() {
        let new = trimmedName
        name = ""
        Task {
            if await account.createPlaylist(named: new, with: songs) { whenDone() }
        }
    }
}
