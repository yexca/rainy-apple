import RainyScreens
import SwiftUI

/// What can be done with the playlist on the page. Only its page knows whether the listener may change it.
struct PlaylistMenu: View {
    let model: PlaylistModel
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator
    @State private var isDeleting = false

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            CollectionActions(collection: .playlist(model.id))
            if model.canChange(with: account) {
                Divider()
                Button("Edit Details…", systemImage: "pencil") { navigator.form = model.makeForm() }
                if !model.rows.isEmpty {
                    Button("Edit Songs", systemImage: "arrow.up.arrow.down") { model.startEditing() }
                        .disabled(model.isSaving)
                }
                Divider()
                Button("Delete Playlist", systemImage: "trash", role: .destructive) { isDeleting = true }
            }
        }
        .confirmationDialog(
            "Delete “\(model.loader.value?.playlist.name ?? "")”?", isPresented: $isDeleting, titleVisibility: .visible,
            presenting: model.loader.value?.playlist
        ) { playlist in
            Button("Delete Playlist", role: .destructive) { Task { await account.delete(playlist) } }
        } message: { _ in
            Text("The playlist will be deleted for everyone. The songs stay in your library.")
        }
    }
}
