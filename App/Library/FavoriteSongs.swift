import RainyModel
import RainyScreens
import SwiftUI

struct FavoriteSongs: View {
    let tracks: [Track]
    @Environment(Account.self) private var account

    var body: some View {
        if tracks.isEmpty {
            NoFavorites(title: "No Favorite Songs Yet")
        } else {
            PageList {
                PlayButtons { account.play(tracks, shuffled: $0) }
                    .disabled(!account.canPlay(tracks))
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                ForEach(tracks) { track in
                    SongRow(track: track, page: .section(.favorites)) {
                        account.play(tracks, from: tracks.firstIndex { $0.id == track.id })
                    }
                }
                CompanionRoom()
            }
        }
    }
}
