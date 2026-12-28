import RainyModel
import RainyPlayer
import RainyScreens
import SwiftUI

/// What can be done with a song, for its menus.
struct SongActions: View {
    let track: Track
    /// The part of the queue the menu is about, which can be a song inside the track's file.
    var entry: QueueEntry?
    /// The page the menu is on. It does not lead to itself.
    var page: Destination?
    /// Takes the song out of the playlist on the page, where the listener may do that.
    var remove: (() -> Void)?

    @Environment(Account.self) private var account
    @Environment(\.openPage) private var openPage
    @Environment(PlaylistRequest.self) private var request
    @Environment(SegmentsRequest.self) private var segments
    @Environment(ShareRequest.self) private var share

    var body: some View {
        if !account.isLost(track) {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { account.playNext([track]) }
            Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
                account.addToQueue([track])
            }
            if track.segmentCount > 0 {
                Button("Songs…", systemImage: "list.number") { segments.track = track }
            }
        }
        if account.offersSimilar(to: track) {
            Button("Play Similar Songs", systemImage: "wand.and.sparkles") {
                Task { await account.playSimilar(to: track) }
            }
        }
        if !account.isReadOnly {
            Button("Add to Playlist…", systemImage: "text.badge.plus") { request.songs = SongsToAdd([track]) }
            StarButton(item: track)
        }
        SongDownloadActions(track: track)
        Button("Share…", systemImage: "square.and.arrow.up") {
            share.song = SongToShare(entry ?? QueueEntry(track))
        }
        Divider()
        if let album = track.albumId, page != .album(album) {
            Button("Go to Album", systemImage: "square.stack") { openPage(.album(album)) }
        }
        ArtistLinks(artists: track.artists, fallback: track.artistId, page: page)
        if let remove {
            Divider()
            Button("Remove from Playlist", systemImage: "text.badge.minus", role: .destructive, action: remove)
        }
    }
}
