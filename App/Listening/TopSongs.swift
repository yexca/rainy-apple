import RainyModel
import RainyScreens
import SwiftUI

/// The most played songs. Tapping one plays the list from there.
struct TopSongs: View {
    let overview: ListeningOverview
    @Environment(Account.self) private var account

    var body: some View {
        let entries = overview.report.topTracks
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle("Most Played Songs")
            ForEach(entries.indices, id: \.self) { index in
                let entry = entries[index]
                PlayedSongRow(
                    track: account.songToPlay(entry.track), title: entry.name, artist: entry.artist,
                    cover: entry.coverArt, placeholder: entry.placeholder, rank: index + 1
                ) {
                    Text("\(entry.plays) plays")
                } play: {
                    overview.play(entry, with: account)
                }
                if index < entries.count - 1 { Divider() }
            }
        }
    }
}
