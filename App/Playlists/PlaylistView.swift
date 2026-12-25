import RainyModel
import RainyScreens
import SwiftUI

struct PlaylistView: View {
    @Environment(Account.self) private var account
    @State private var model: PlaylistModel

    init(model: PlaylistModel) { _model = State(initialValue: model) }

    private var isEditing: Bool { model.edit != nil }

    var body: some View {
        LoadedView(loader: model.loader) { detail in
            if isEditing {
                PlaylistEditor(model: model)
            } else {
                PlaylistSongs(playlist: detail.playlist, rows: model.rows, remove: removal)
            }
        } placeholder: {
            RowsPlaceholder()
        }
        .navigationTitle(model.loader.value?.playlist.name ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Leaving the page would leave the songs half arranged.
        .navigationBarBackButtonHidden(isEditing)
        .notesCover(model.loader.value?.playlist.coverArt, of: .playlist(model.id), error: model.loader.error)
        .refreshable { await model.loader.reload() }
        .task(id: account.playlistsVersion) { await model.load(from: account) }
        .toolbar {
            if isEditing {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { model.edit = nil }
                        .disabled(model.isSaving)
                        .inBar()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { Task { await model.finishEditing(with: account) } }
                        .disabled(model.isSaving)
                        .confirmsInCover()
                }
            } else {
                if let playlist = model.loader.value?.playlist,
                   account.downloadControl(for: .playlist(playlist)) != nil {
                    ToolbarItem(placement: .primaryAction) { DownloadButton(item: .playlist(playlist)) }
                }
                ToolbarItem(placement: .primaryAction) { PlaylistMenu(model: model) }
            }
        }
    }

    /// nil where the listener may not change the playlist.
    private var removal: ((PlaylistRow.ID) -> Void)? {
        guard model.canChange(with: account) else { return nil }
        return { row in Task { await model.remove(row, with: account) } }
    }
}
