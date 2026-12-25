import RainyModel
import RainyScreens
import SwiftUI

/// Which playlist gets the songs. Only the listener's own ones can be changed. It closes when the server has the songs.
struct PlaylistChooser: View {
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var choice: PlaylistChoice

    init(songs: SongsToAdd) { _choice = State(initialValue: PlaylistChoice(songs)) }

    var body: some View {
        NavigationStack {
            LoadedView(loader: account.playlists) { playlists in
                List {
                    Button { choice.new.isAsking = true } label: {
                        row(isTarget: choice.new.isCreating) { Label("New Playlist", systemImage: "plus") }
                    }
                    ForEach(playlists.filter { $0.ownerId == account.credential.userId }) { playlist in
                        Button { add(to: playlist) } label: {
                            row(isTarget: choice.target == playlist.id) { PlaylistLabel(playlist: playlist) }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .disabled(choice.isAdding)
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
                        .disabled(choice.isAdding)
                        .inBar()
                }
            }
        }
        .environment(\.roomForMascot, .none)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(choice.isAdding)
        #if os(macOS)
        .frame(width: 420, height: 480)
        #endif
        .showsNotices()
        // The window cannot ask while it shows this sheet.
        .signsInAgain()
        .namesPlaylist(choice.new) { Task { if await choice.create(with: account) { dismiss() } } }
    }

    private func row(isTarget: Bool, @ViewBuilder label: () -> some View) -> some View {
        HStack {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
            if isTarget { ProgressView().controlSize(.small) }
        }
        .contentShape(.rect)
    }

    private func add(to playlist: Playlist) {
        Task { if await choice.add(to: playlist, with: account) { dismiss() } }
    }
}
