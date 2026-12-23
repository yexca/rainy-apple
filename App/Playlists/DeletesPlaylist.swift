import RainyScreens
import SwiftUI

extension View {
    /// Asks before a playlist is deleted.
    func deletesPlaylist(_ deletion: PlaylistDeletion) -> some View { modifier(DeletesPlaylist(deletion: deletion)) }
}

private struct DeletesPlaylist: ViewModifier {
    @Bindable var deletion: PlaylistDeletion
    @Environment(Account.self) private var account

    func body(content: Content) -> some View {
        // Not a confirmation dialog: that belongs to the button of the page, which is gone when the width changes.
        content.alert(
            "Delete “\(deletion.playlist?.name ?? "")”?", isPresented: $deletion.isAsking, presenting: deletion.playlist
        ) { playlist in
            Button("Delete Playlist", role: .destructive) { Task { await account.delete(playlist) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The playlist will be deleted for everyone. The songs stay in your library.")
        }
    }
}
