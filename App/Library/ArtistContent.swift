import RainyModel
import RainyScreens
import SwiftUI

/// The content of an artist's page.
struct ArtistContent: View {
    let detail: ArtistDetail
    @Environment(Account.self) private var account
    @State private var showsAllSongs = false

    private static let fewSongs = 5
    private var allSongs: SongCollection? { detail.artist.songs }
    private var songs: ArraySlice<Track> { detail.topTracks.prefix(showsAllSongs ? .max : Self.fewSongs) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                header
                if !detail.topTracks.isEmpty { topSongs }
                AlbumSection(title: "Albums", albums: detail.albums)
                AlbumSection(title: "Appears On", albums: detail.appearsOn)
                AlbumSection(title: "Group Albums", albums: detail.groupAlbums)
                AlbumSection(title: "Programs", albums: detail.programs)
                PeopleSection(title: "Members", people: detail.members)
                PeopleSection(title: "Member Of", people: detail.memberOf)
            }
            .pageMargins()
            CompanionRoom()
        }
        .glowsAtTheTop(of: detail.artist.coverArt)
    }

    private var header: some View {
        CollectionHeader(cover: detail.artist.coverArt, symbol: "music.microphone", title: detail.artist.name) {
            HStack(spacing: 6) {
                if detail.artist.albumCount > 0 {
                    Text("\(detail.artist.albumCount) albums")
                    if allSongs != nil { Text(verbatim: "·").accessibilityHidden(true) }
                }
                if allSongs != nil { Text("\(detail.artist.songCount) songs") }
            }
            .font(.subheadline)
            .foregroundStyle(.quiet)
        } buttons: {
            if let allSongs {
                PlayButtons { shuffled in Task { await account.play(allSongs, shuffled: shuffled) } }
            }
        }
        .environment(\.placeholderArt, .artist)
    }

    private var topSongs: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Top Songs") {
                if detail.topTracks.count > Self.fewSongs {
                    Button(showsAllSongs ? "Show Less" : "See All") { showsAllSongs.toggle() }
                        .buttonStyle(.borderless)
                }
            }
            ForEach(songs) { track in
                SongRow(track: track, page: .artist(detail.artist.id)) {
                    account.play(detail.topTracks, from: detail.topTracks.firstIndex { $0.id == track.id })
                }
                if track.id != songs.last?.id { Divider() }
            }
        }
    }
}
