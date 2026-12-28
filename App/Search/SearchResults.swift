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
        PageList {
            if !result.artists.isEmpty {
                PageSection {
                    ForEach(result.artists) { artist in
                        NavigationLink(value: Destination.artist(artist.id)) { ArtistLabel(artist: artist) }
                    }
                } title: {
                    Text("Artists").foregroundStyle(.sectionTitle)
                }
            }
            if !result.albums.isEmpty {
                PageSection {
                    AlbumShelf(albums: result.albums, isInList: true)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowSeparator(.hidden)
                } title: {
                    Text("Albums").foregroundStyle(.sectionTitle)
                }
            }
            if !playlists.isEmpty {
                PageSection {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: Destination.playlist(playlist.id)) { PlaylistLabel(playlist: playlist) }
                    }
                } title: {
                    Text("Playlists").foregroundStyle(.sectionTitle)
                }
            }
            if !result.tracks.isEmpty {
                PageSection {
                    ForEach(result.tracks) { track in
                        SongRow(track: track, page: nil) {
                            keep()
                            account.play(result.tracks, from: result.tracks.firstIndex { $0.id == track.id })
                        }
                    }
                } title: {
                    Text("Songs").foregroundStyle(.sectionTitle)
                }
            }
            CompanionRoom()
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.immediately)
        #endif
        .onDisappear(perform: keep)
    }
}
