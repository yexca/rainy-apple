import RainyScreens
import SwiftUI

/// What can be done with all songs of an album, an artist, or a playlist, for their menus.
struct CollectionActions: View {
    let collection: SongCollection
    /// nil for what is not downloaded as a whole.
    var download: DownloadItem?
    @Environment(Account.self) private var account
    @Environment(PlaylistRequest.self) private var request

    var body: some View {
        Button("Play", systemImage: "play") { Task { await account.play(collection, shuffled: false) } }
        Button("Shuffle", systemImage: "shuffle") { Task { await account.play(collection, shuffled: true) } }
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            Task { await account.playNext(collection) }
        }
        Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
            Task { await account.addToQueue(collection) }
        }
        if !account.isReadOnly {
            Button("Add to Playlist…", systemImage: "text.badge.plus") { request.songs = SongsToAdd(collection) }
        }
        if let download { DownloadActions(item: download) }
    }
}
