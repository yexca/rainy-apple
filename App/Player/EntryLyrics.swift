import RainyAPI
import RainyPlayer
import RainyScreens
import SwiftUI

/// The lyrics of one entry of the queue.
struct EntryLyrics: View {
    let entry: QueueEntry
    @Environment(Account.self) private var account
    @State private var loader = Loader<LyricSheet>()

    var body: some View {
        Group {
            if let sheet = loader.value {
                if sheet.isEmpty {
                    ContentUnavailableView("No Lyrics", systemImage: "quote.bubble")
                } else {
                    LyricLines(sheet: sheet, player: account.player)
                }
            } else if let error = loader.error {
                FailureView(error: error) { await loader.reload() }
            } else {
                Color.clear
            }
        }
        .environment(\.roomForMascot, .none)
        .task(id: account.version) {
            await loader.update(to: account.version) { () throws(APIError) in try await account.lyrics(of: entry) }
        }
    }
}
