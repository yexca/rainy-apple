import RainyModel
import RainyScreens
import SwiftUI

/// What can be done with the download of an album, a playlist, or the favorites, for their menus.
struct DownloadActions: View {
    let item: DownloadItem
    @Environment(Account.self) private var account
    @Environment(Navigator.self) private var navigator

    var body: some View {
        DownloadMenuItems(item: item) { navigator.perform($0, on: item, for: account) }
    }
}

/// The same for a song. Its menu is also there where no window could ask, so it says by itself what would be lost.
struct SongDownloadActions: View {
    let track: Track
    @Environment(Account.self) private var account

    var body: some View { DownloadMenuItems(item: .song(track)) { account.perform($0, on: track) } }
}

private struct DownloadMenuItems: View {
    let item: DownloadItem
    let perform: (DownloadAction) -> Void
    @Environment(Account.self) private var account

    var body: some View {
        ForEach(account.downloadControl(for: item)?.actions ?? [], id: \.self) { action in
            if action == .remove, case .song = item, account.loss(with: item) != .nothing {
                Menu(String(localized: action.title), systemImage: action.symbol) {
                    Section(account.loss(with: item).text) { button(for: action) }
                }
            } else {
                button(for: action)
            }
        }
    }

    private func button(for action: DownloadAction) -> some View {
        Button(
            String(localized: action.title), systemImage: action.symbol, role: action == .remove ? .destructive : nil
        ) { perform(action) }
    }
}
