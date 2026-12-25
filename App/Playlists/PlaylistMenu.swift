import RainyScreens
import SwiftUI

/// What can be done with the playlist on the page. Only its page knows whether the listener may change it.
struct PlaylistMenu: View {
    let model: PlaylistModel
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            CollectionActions(
                collection: .playlist(model.id), download: model.loader.value.map { .playlist($0.playlist) }
            )
            if model.canChange(with: account) {
                Divider()
                Button("Edit Details…", systemImage: "pencil") { navigator.form = model.makeForm() }
                if !model.rows.isEmpty {
                    Button("Edit Songs", systemImage: "arrow.up.arrow.down") { model.startEditing() }
                        .disabled(model.isSaving)
                }
                Divider()
                if let playlist = model.loader.value?.playlist {
                    Button("Delete Playlist", systemImage: "trash", role: .destructive) {
                        navigator.deletion.ask(about: playlist)
                    }
                }
            }
        }
        .inBar()
    }
}
