import RainyScreens
import SwiftUI

/// The songs of a playlist to drag and to remove.
struct PlaylistEditor: View {
    let model: PlaylistModel

    var body: some View {
        List {
            ForEach(model.edit?.rows ?? []) { row in
                PlaylistEditorRow(row: row, model: model)
            }
            .onMove { model.edit?.move($0, before: $1) }
        }
        .pageList()
        #if os(iOS)
        // Shows the handles. A Mac has no such mode, and its rows can always be dragged.
        .environment(\.editMode, .constant(.active))
        #endif
        .disabled(model.isSaving)
        .overlay {
            if model.edit?.rows.isEmpty == true {
                ContentUnavailableView(
                    "All Songs Removed", systemImage: "music.note.list", description: Text("Choose Done to save.")
                )
            }
        }
    }
}
