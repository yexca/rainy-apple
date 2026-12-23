import RainyModel
import RainyScreens
import SwiftUI

struct SearchResults: View {
    let result: SearchResult
    let playlists: [Playlist]
    /// The listener found something: the search is worth keeping.
    let keep: () -> Void
    @Environment(Account.self) private var account

    var body: some View {
        List {
            if !result.artists.isEmpty {
                Section("Artists") {
                    ForEach(result.artists) { artist in
                        NavigationLink(value: Destination.artist(artist.id)) { ArtistLabel(artist: artist) }
                    }
                }
            }
            if !result.albums.isEmpty {
                Section("Albums") {
                    AlbumShelf(albums: result.albums, isInList: true)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowSeparator(.hidden)
                }
            }
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: Destination.playlist(playlist.id)) { PlaylistLabel(playlist: playlist) }
                    }
                }
            }
            if !result.tracks.isEmpty {
                Section("Songs") {
                    ForEach(result.tracks) { track in
                        SongRow(track: track, page: nil) {
                            keep()
                            account.play(result.tracks, from: result.tracks.firstIndex { $0.id == track.id })
                        }
                    }
                }
            }
        }
        .pageList()
        #if os(iOS)
        .scrollDismissesKeyboard(.immediately)
        #endif
        .onDisappear(perform: keep)
    }
}
