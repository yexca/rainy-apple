import RainyModel
import RainyScreens
import SwiftUI

/// The content of a mix's page.
struct MixSongs: View {
    let mix: Mix
    @Environment(Account.self) private var account

    var body: some View {
        PageList {
            header
                .listRowSeparator(.hidden)
            ForEach(mix.tracks) { track in
                SongRow(track: track, page: .mix(mix.kind)) {
                    account.play(mix.tracks, from: mix.tracks.firstIndex { $0.id == track.id })
                }
            }
            CompanionRoom()
        }
    }

    private var header: some View {
        CollectionHeader(title: String(localized: mix.kind.title)) { width in
            MixCover(covers: mix.covers, width: width, cornerRadius: 14)
        } details: {
            Group {
                if let period = mix.periodText { Text(period) }
                SongCount(count: mix.tracks.count, duration: mix.tracks.reduce(0) { $0 + $1.duration })
            }
            .font(.subheadline)
            .foregroundStyle(.quiet)
        } buttons: {
            PlayButtons { account.play(mix.tracks, shuffled: $0) }
                .disabled(!account.canPlay(mix.tracks))
        }
        .padding(.vertical, 8)
    }
}
