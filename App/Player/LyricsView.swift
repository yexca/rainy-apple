import RainyScreens
import SwiftUI

/// The lyrics of what plays.
struct LyricsView: View {
    @Environment(Account.self) private var account

    var body: some View {
        ZStack {
            if let entry = account.player.current {
                // Each song has a view of its own, so nothing that was loaded for another one can show up in it.
                EntryLyrics(entry: entry).id(entry.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
