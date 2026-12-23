import RainyModel
import RainyScreens
import SwiftUI

/// Which playlist gets the songs. Only the listener's own ones can be changed.
struct PlaylistChooser: View {
    let songs: SongsToAdd
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            LoadedView(loader: account.playlists) { playlists in
                List {
                    Button("New Playlist", systemImage: "plus") { isCreating = true }
                    ForEach(playlists.filter { $0.ownerId == account.credential.userId }) { playlist in
                        Button { add(to: playlist) } label: {
                            PlaylistLabel(playlist: playlist)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } placeholder: {
                RowsPlaceholder()
            }
            .navigationTitle("Add to Playlist")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(width: 420, height: 480)
        #endif
        .showsNotices()
        // The window cannot ask while it shows this sheet.
        .signsInAgain()
        .createsPlaylist(isPresented: $isCreating, with: songs) { dismiss() }
    }

    private func add(to playlist: Playlist) {
        Task { await account.add(songs, to: playlist) }
        dismiss()
    }
}
