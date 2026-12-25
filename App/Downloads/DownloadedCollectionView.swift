import RainyKit
import RainyModel
import RainyScreens
import SwiftUI

/// An album or a playlist that the server does not have, made of what is on this device.
struct DownloadedCollectionView: View {
    let target: DownloadTarget
    @Environment(Account.self) private var account

    private var item: DownloadItem? { account.session.downloads.collection(target)?.item }
    private var album: Album? { if case .album(let album)? = item { album } else { nil } }
    private var playlist: Playlist? { if case .playlist(let playlist)? = item { playlist } else { nil } }
    private var name: String { album?.name ?? playlist?.name ?? "" }
    private var cover: String { album?.coverArt ?? playlist?.coverArt ?? "" }

    var body: some View {
        let tracks = account.downloadedTracks(of: target)
        Group {
            if tracks.isEmpty {
                BlankPage("Not on This Device", symbol: "arrow.down.circle", pose: .empty)
            } else {
                PageList {
                    header(tracks)
                        .listRowSeparator(.hidden)
                    // The same song can be in a list twice.
                    ForEach(tracks.indices, id: \.self) { index in
                        SongRow(
                            track: tracks[index], lead: lead(of: tracks[index]), page: album.map { .album($0.id) },
                            artist: album?.artist ?? "", needsFile: true
                        ) {
                            account.playDownload(target, from: index)
                        }
                    }
                    CompanionRoom()
                }
                .glowsAtTheTop(of: cover)
            }
        }
        .navigationTitle(name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .notesCover(cover, of: .download(target), error: nil)
        .toolbar {
            if let item { ToolbarItem(placement: .primaryAction) { DownloadButton(item: item) } }
        }
    }

    private func lead(of track: Track) -> SongRow.Lead {
        guard let album else { return .cover }
        return album.program ? .cover : .number(track.trackNumber)
    }

    private func header(_ tracks: [Track]) -> some View {
        CollectionHeader(
            cover: cover, symbol: album == nil ? "music.note.list" : "square.stack", title: name
        ) {
            if let album { AlbumArtists(album: album).font(.title3) }
            Group {
                SongCount(
                    count: tracks.count, duration: tracks.reduce(0) { $0 + $1.duration },
                    areEpisodes: album?.program == true
                )
                // It can come back while the page is open.
                if account.session.downloads.collection(target)?.isGone == true {
                    WarningText("Not on the server. This is what’s on this device.")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.quiet)
        } buttons: {
            PlayButtons { account.playDownload(target, shuffled: $0) }
                .disabled(!tracks.contains(where: account.isHere))
        }
        .padding(.vertical, 8)
        .environment(\.placeholderArt, album?.placeholder ?? .playlist)
    }
}
