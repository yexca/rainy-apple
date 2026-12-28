import RainyKit
import RainyModel
import RainyScreens
import SwiftUI

/// The music on this device, and what is on its way. Everything here works without the server.
struct DownloadsView: View {
    @Environment(Account.self) private var account

    var body: some View {
        Group {
            let collections = account.downloadedCollections
            let songs = account.downloadedSongs
            if collections.isEmpty && songs.isEmpty {
                BlankPage(
                    "Nothing Downloaded Yet", symbol: "arrow.down.circle", pose: .empty,
                    description: "Download albums, playlists, or songs to play them without a connection."
                )
            } else {
                PageList {
                    DownloadActivityRow()
                    if account.downloadedCount > 0 {
                        PlayButtons { account.playDownloads(shuffled: $0) }
                            .frame(maxWidth: .infinity)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(collections) { DownloadedCollectionRow(collection: $0) }
                    DownloadedSongs(title: "Only on This Device", songs: account.songsOnlyHere)
                    DownloadedSongs(title: "Songs", songs: songs)
                    if account.downloadedCount > 0 {
                        size
                            .listRowSeparator(.hidden)
                    }
                    CompanionRoom()
                }
            }
        }
        .navigationTitle("Downloaded")
    }

    private var size: some View {
        let count = Text("\(account.downloadedCount) songs")
        let size = account.downloadedByteCount.formatted(.byteCount(style: .file))
        return Text("\(count), \(size)")
            .font(.footnote)
            .foregroundStyle(.quiet)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}

private struct DownloadedSongs: View {
    let title: LocalizedStringResource
    let songs: [SongDownload]
    @Environment(Account.self) private var account

    var body: some View {
        if !songs.isEmpty {
            PageSection {
                ForEach(songs) { song in
                    DownloadedSongRow(song: song) {
                        account.play(songs.map(\.track), from: songs.firstIndex { $0.id == song.id })
                    }
                }
            } title: {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.sectionTitle)
            }
        }
    }
}

/// Reads the state of its song itself, so that only this row is drawn again when it changes.
private struct DownloadedSongRow: View {
    let song: SongDownload
    let play: () -> Void

    var body: some View { SongRow(track: song.track, page: .section(.downloads), note: note, play: play) }

    private var note: LocalizedStringResource? {
        if case .failed(let failure) = song.state { return failure.text }
        guard song.isOnlyCopy else { return nil }
        return song.isGone ? "Not on the server" : DownloadFailure.missing.text
    }
}
